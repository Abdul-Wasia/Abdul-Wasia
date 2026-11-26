import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class ExamScheduleScreen extends StatefulWidget {
  const ExamScheduleScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<ExamScheduleScreen> createState() => _ExamScheduleScreenState();
}

class _ExamScheduleScreenState extends State<ExamScheduleScreen> {
  List<Map<String, Object?>> _exams = [];
  bool _loading = true;
  String? _error;

  bool get _canSchedule =>
      const {'FA', 'Principal', 'IT_Admin'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final exams = await widget.repository.getExamSchedule(widget.user);
      if (!mounted) return;
      setState(() {
        _exams = exams;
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

  Future<void> _scheduleExam() async {
    final gradeController = TextEditingController();
    final subjectController = TextEditingController();
    final dateController = TextEditingController(
      text: DateTime.now()
          .add(const Duration(days: 7))
          .toIso8601String()
          .substring(0, 10),
    );
    final roomController = TextEditingController();
    var examType = 'Mid-Term';
    TimeOfDay? startTime;
    TimeOfDay? endTime;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Schedule an exam'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: gradeController,
                  decoration: const InputDecoration(labelText: 'Grade'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: subjectController,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: examType,
                  decoration: const InputDecoration(labelText: 'Exam type'),
                  items: const [
                    DropdownMenuItem(value: 'Quiz', child: Text('Quiz')),
                    DropdownMenuItem(
                      value: 'Mid-Term',
                      child: Text('Mid-Term'),
                    ),
                    DropdownMenuItem(
                      value: 'Final-Term',
                      child: Text('Final-Term'),
                    ),
                    DropdownMenuItem(
                      value: 'Assignment',
                      child: Text('Assignment'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setDialogState(() => examType = value);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: dateController,
                  decoration: const InputDecoration(
                    labelText: 'Exam date (YYYY-MM-DD)',
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Start time (optional)'),
                  trailing: Text(startTime?.format(context) ?? 'Not set'),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime:
                          startTime ?? const TimeOfDay(hour: 8, minute: 0),
                    );
                    if (value != null) {
                      setDialogState(() => startTime = value);
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('End time (optional)'),
                  trailing: Text(endTime?.format(context) ?? 'Not set'),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime:
                          endTime ?? const TimeOfDay(hour: 9, minute: 0),
                    );
                    if (value != null) {
                      setDialogState(() => endTime = value);
                    }
                  },
                ),
                TextField(
                  controller: roomController,
                  decoration: const InputDecoration(
                    labelText: 'Room (optional)',
                  ),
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
              child: const Text('Save exam'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) {
      gradeController.dispose();
      subjectController.dispose();
      dateController.dispose();
      roomController.dispose();
      return;
    }
    try {
      await widget.repository.scheduleExam(
        widget.user,
        grade: gradeController.text,
        subject: subjectController.text,
        examType: examType,
        examDate: dateController.text.trim(),
        startMinute: startTime == null
            ? null
            : startTime!.hour * 60 + startTime!.minute,
        endMinute: endTime == null
            ? null
            : endTime!.hour * 60 + endTime!.minute,
        room: roomController.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Exam scheduled.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      gradeController.dispose();
      subjectController.dispose();
      dateController.dispose();
      roomController.dispose();
    }
  }

  String _timeLabel(Object? value) {
    if (value is! int) return '';
    final hour = value ~/ 60;
    final minute = value % 60;
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Exam Schedule'),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.pop(context),
      ),
    ),
    floatingActionButton: _canSchedule
        ? FloatingActionButton.extended(
            onPressed: _scheduleExam,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Schedule exam'),
          )
        : null,
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text('Error: $_error'))
        : _exams.isEmpty
        ? const Center(child: Text('No exams scheduled.'))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _exams.length,
              itemBuilder: (context, index) {
                final exam = _exams[index];
                final start = _timeLabel(exam['start_minute']);
                final end = _timeLabel(exam['end_minute']);
                final time = start.isEmpty || end.isEmpty
                    ? ''
                    : ' · $start–$end';
                return Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.edit_calendar_rounded),
                    ),
                    title: Text(
                      '${exam['exam_type']} · ${exam['subject']}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Grade ${exam['grade']} · ${exam['exam_date']}$time'
                      '${(exam['room'] as String? ?? '').isEmpty ? '' : ' · ${exam['room']}'}',
                    ),
                  ),
                );
              },
            ),
          ),
  );
}
