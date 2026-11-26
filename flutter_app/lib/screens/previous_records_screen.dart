import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data_repository.dart';
import '../local_database.dart';

class PreviousRecordsScreen extends StatefulWidget {
  const PreviousRecordsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<PreviousRecordsScreen> createState() => _PreviousRecordsScreenState();
}

class _PreviousRecordsScreenState extends State<PreviousRecordsScreen> {
  List<Map<String, Object?>> _records = [];
  bool _loading = true;
  String? _error;
  final _studentIdCtrl = TextEditingController();

  bool get _isStudent => widget.user.role == 'Student';
  bool get _canManage =>
      const {'IT_Admin', 'Principal', 'FA', 'Teacher'}.contains(
        widget.user.role,
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _studentIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final studentId = _isStudent
          ? null
          : int.tryParse(_studentIdCtrl.text.trim());
      final rows = await widget.repository.getPreviousRecords(
        widget.user,
        studentUserId: studentId,
      );
      if (!mounted) return;
      setState(() {
        _records = rows;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _addRecord() async {
    final studentCtrl = TextEditingController(text: _studentIdCtrl.text.trim());
    final schoolCtrl = TextEditingController();
    final prevGradeCtrl = TextEditingController();
    final yearCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final dateCtrl = TextEditingController();
    final detailsCtrl = TextEditingController();
    var recordType = 'Result';
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add Previous Record'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: studentCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Student user ID',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: schoolCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Previous school',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: prevGradeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Previous grade',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: yearCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Academic year (e.g. 2024-2025)',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: recordType,
                  decoration: const InputDecoration(labelText: 'Record type'),
                  items: [
                    for (final type in [
                      'Subject',
                      'Assignment',
                      'Result',
                      'Attendance',
                      'Note',
                      'Other',
                    ])
                      DropdownMenuItem(value: type, child: Text(type)),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => recordType = value ?? 'Result'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: dateCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Record date (YYYY-MM-DD, optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: detailsCtrl,
                  decoration: const InputDecoration(labelText: 'Details'),
                  maxLines: 2,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (created != true || !mounted) return;
    final studentId = int.tryParse(studentCtrl.text.trim());
    if (studentId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid student user ID.')),
      );
      return;
    }
    try {
      await widget.repository.addPreviousRecord(
        widget.user,
        studentUserId: studentId,
        previousSchool: schoolCtrl.text,
        previousGrade: prevGradeCtrl.text,
        academicYear: yearCtrl.text,
        recordType: recordType,
        subjectName: subjectCtrl.text,
        title: titleCtrl.text,
        recordDate: dateCtrl.text.trim().isEmpty ? null : dateCtrl.text.trim(),
        details: detailsCtrl.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Previous record saved.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e')),
        );
      }
    }
  }

  Future<void> _deleteRecord(Map<String, Object?> record) async {
    final id = record['id'] as int?;
    if (id == null) return;
    try {
      await widget.repository.deletePreviousRecord(widget.user, id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Previous Academic Records')),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _addRecord,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add record'),
            )
          : null,
      body: Column(
        children: [
          if (!_isStudent)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _studentIdCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Filter by student user ID',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: _load,
                    child: const Text('Load'),
                  ),
                ],
              ),
            ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Center(child: Text('Error: $_error'));
    if (_records.isEmpty) {
      return const Center(child: Text('No previous academic records.'));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _records.length,
        itemBuilder: (context, index) {
          final record = _records[index];
          final marks = record['marks_obtained_hundredths'] as int?;
          final total = record['total_marks_hundredths'] as int?;
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          record['title'] as String? ?? 'Record',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      Chip(
                        label: Text(
                          record['record_type'] as String? ?? 'Other',
                        ),
                        backgroundColor:
                            SchoolColors.primary.withValues(alpha: 0.1),
                      ),
                      if (_canManage)
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _deleteRecord(record),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${record['previous_school']}'
                    '${(record['previous_grade'] as String? ?? '').isEmpty ? '' : ' · ${record['previous_grade']}'}'
                    '${(record['academic_year'] as String? ?? '').isEmpty ? '' : ' · ${record['academic_year']}'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: SchoolColors.muted,
                    ),
                  ),
                  if (!_isStudent) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Student: ${record['student_name']} '
                      '(${record['student_username']})',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                  if ((record['subject_name'] as String? ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text('Subject: ${record['subject_name']}'),
                  ],
                  if ((record['details'] as String? ?? '').isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(record['details'] as String),
                  ],
                  if (marks != null && total != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Marks: ${(marks / 100).toStringAsFixed(1)} / '
                      '${(total / 100).toStringAsFixed(1)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                  if ((record['record_date'] as String? ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Date: ${record['record_date']}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: SchoolColors.muted,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
