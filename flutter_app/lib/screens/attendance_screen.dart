import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({
    required this.repository,
    required this.user,
    this.overrideMode = false,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;
  final bool overrideMode;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final _dateController = TextEditingController();
  final _reasonController = TextEditingController();
  List<Map<String, String>> _classes = [];
  List<Map<String, Object?>> _timetable = [];
  String? _selectedGrade;
  String? _selectedSection;
  String? _selectedSubject;
  String? _selectedDate;
  List<Map<String, Object?>> _students = [];
  Map<int, String> _statuses = {};
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now().toIso8601String().substring(0, 10);
    _dateController.text = _selectedDate!;
    _loadClasses();
  }

  @override
  void dispose() {
    _dateController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _loadClasses() async {
    try {
      final classes = widget.overrideMode
          ? await widget.repository.getAttendanceOverrideClasses(
              widget.user,
              date: _selectedDate!,
            )
          : await widget.repository.getClasses(widget.user);
      final timetable = widget.user.role == 'Teacher'
          ? await widget.repository.getTimetable(widget.user)
          : <Map<String, Object?>>[];
      if (!mounted) return;
      setState(() {
        _classes = classes;
        _timetable = timetable;
        _selectFirstAvailableClass();
      });
      await _loadRoster();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  List<Map<String, Object?>> get _availableClasses {
    if (widget.user.role != 'Teacher' && !widget.overrideMode) {
      return _classes
          .map(
            (entry) => <String, Object?>{
              'grade': entry['grade'],
              'section': entry['section'],
              'subject': entry['subject'],
            },
          )
          .toList();
    }
    if (widget.overrideMode) {
      return _classes
          .map(
            (entry) => <String, Object?>{
              'grade': entry['grade'],
              'section': entry['section'],
              'subject': entry['subject'],
            },
          )
          .toList();
    }
    final date = DateTime.tryParse(_selectedDate ?? '');
    if (date == null ||
        date.toIso8601String().substring(0, 10) != _selectedDate ||
        date.weekday == DateTime.sunday) {
      return [];
    }
    const weekdays = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    return _timetable
        .where(
          (entry) =>
              entry['day'] == weekdays[date.weekday - 1] &&
              entry['period'] == 1,
        )
        .toList();
  }

  List<String> get _availableGrades => _availableClasses
      .map((entry) => entry['grade'] as String)
      .toSet()
      .toList();

  List<String> get _availableSections => _availableClasses
      .where((entry) => entry['grade'] == _selectedGrade)
      .map((entry) => entry['section'] as String)
      .toSet()
      .toList();

  List<String> get _availableSubjects => _availableClasses
      .where(
        (entry) =>
            entry['grade'] == _selectedGrade &&
            entry['section'] == _selectedSection,
      )
      .map((entry) => entry['subject'] as String?)
      .whereType<String>()
      .toSet()
      .toList();

  void _selectFirstAvailableClass() {
    final available = _availableClasses;
    if (!available.any(
      (entry) =>
          entry['grade'] == _selectedGrade &&
          entry['section'] == _selectedSection,
    )) {
      _selectedGrade = available.isEmpty
          ? null
          : available.first['grade'] as String;
      _selectedSection = available.isEmpty
          ? null
          : available.first['section'] as String;
    }
    final subjects = _availableSubjects;
    if (!subjects.contains(_selectedSubject)) {
      _selectedSubject = subjects.isEmpty ? null : subjects.first;
    }
  }

  Future<void> _chooseDate() async {
    final initial = DateTime.tryParse(_selectedDate ?? '') ?? DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    setState(() {
      _selectedDate = date.toIso8601String().substring(0, 10);
      _dateController.text = _selectedDate!;
      _selectFirstAvailableClass();
      _students = [];
      _statuses = {};
    });
    if (widget.overrideMode) {
      await _loadClasses();
    } else {
      await _loadRoster();
    }
  }

  Future<void> _loadRoster() async {
    final validSelection = _availableClasses.any(
      (entry) =>
          entry['grade'] == _selectedGrade &&
          entry['section'] == _selectedSection &&
          ((!widget.overrideMode && widget.user.role != 'Teacher') ||
              entry['subject'] == _selectedSubject),
    );
    if (!validSelection || _selectedDate == null) {
      setState(() {
        _students = [];
        _statuses = {};
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final students = await widget.repository.getStudentsInClass(
        widget.user,
        grade: _selectedGrade!,
        section: _selectedSection!,
      );
      final saved = await widget.repository.getClassAttendance(
        widget.user,
        grade: _selectedGrade!,
        section: _selectedSection!,
        date: _selectedDate,
        subject: widget.overrideMode ? _selectedSubject : null,
      );
      final savedStatuses = {
        for (final entry in saved)
          if (entry['status'] != null)
            entry['id']! as int: entry['status']! as String,
      };
      if (!mounted) return;
      final attendanceStudents = widget.overrideMode
          ? students
                .where(
                  (student) => savedStatuses.containsKey(student['id']! as int),
                )
                .toList()
          : students;
      setState(() {
        _students = attendanceStudents;
        _statuses = {
          for (final student in attendanceStudents)
            student['id']! as int:
                savedStatuses[student['id']! as int] ?? 'Present',
        };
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

  Future<void> _saveAttendance() async {
    if (_selectedGrade == null ||
        _selectedSection == null ||
        _selectedDate == null) {
      return;
    }
    setState(() => _loading = true);
    try {
      if (widget.overrideMode) {
        await widget.repository.overrideStudentAttendance(
          widget.user,
          grade: _selectedGrade!,
          section: _selectedSection!,
          subject: _selectedSubject!,
          date: _selectedDate!,
          statuses: _statuses,
          reason: _reasonController.text,
        );
      } else {
        await widget.repository.saveStudentAttendance(
          widget.user,
          grade: _selectedGrade!,
          section: _selectedSection!,
          date: _selectedDate!,
          statuses: _statuses,
          subject: widget.user.role == 'Teacher' ? _selectedSubject ?? '' : '',
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.overrideMode
                ? 'Attendance override saved.'
                : 'Attendance saved.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed: $e')));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.overrideMode ? 'Attendance Override' : 'Class Attendance',
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        decoration: const InputDecoration(
                          labelText: 'Grade',
                          border: OutlineInputBorder(),
                        ),
                        initialValue: _selectedGrade,
                        items: _availableGrades
                            .map(
                              (grade) => DropdownMenuItem(
                                value: grade,
                                child: Text('Grade $grade'),
                              ),
                            )
                            .toList(),
                        onChanged: _availableGrades.isEmpty
                            ? null
                            : (value) {
                                setState(() {
                                  _selectedGrade = value;
                                  _selectedSection = null;
                                  _selectedSubject = null;
                                  _students = [];
                                  _statuses = {};
                                  _selectFirstAvailableClass();
                                });
                                _loadRoster();
                              },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        decoration: const InputDecoration(
                          labelText: 'Section',
                          border: OutlineInputBorder(),
                        ),
                        initialValue: _selectedSection,
                        items: _availableSections
                            .map(
                              (section) => DropdownMenuItem(
                                value: section,
                                child: Text(section),
                              ),
                            )
                            .toList(),
                        onChanged: _availableSections.isEmpty
                            ? null
                            : (value) {
                                setState(() {
                                  _selectedSection = value;
                                  _selectedSubject = null;
                                  _selectFirstAvailableClass();
                                  _students = [];
                                  _statuses = {};
                                });
                                _loadRoster();
                              },
                      ),
                    ),
                  ],
                ),
                if (widget.user.role == 'Teacher' || widget.overrideMode) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    decoration: InputDecoration(
                      labelText: widget.overrideMode
                          ? 'Subject'
                          : 'First-period subject',
                      border: OutlineInputBorder(),
                    ),
                    initialValue: _selectedSubject,
                    items: _availableSubjects
                        .map(
                          (subject) => DropdownMenuItem(
                            value: subject,
                            child: Text(subject),
                          ),
                        )
                        .toList(),
                    onChanged: _availableSubjects.isEmpty
                        ? null
                        : (value) {
                            setState(() => _selectedSubject = value);
                            _loadRoster();
                          },
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Attendance date',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.calendar_month_rounded),
                  ),
                  controller: _dateController,
                  readOnly: true,
                  onTap: _chooseDate,
                ),
                if (widget.overrideMode) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _reasonController,
                    maxLines: 2,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Reason for override',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Only existing records for the selected date and subject '
                    'can be changed. The reason is saved to the activity log.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 40,
                  child: FilledButton(
                    onPressed:
                        _loading ||
                            _students.isEmpty ||
                            (widget.overrideMode &&
                                _reasonController.text.trim().isEmpty)
                        ? null
                        : _saveAttendance,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save Attendance'),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Error: $_error',
                style: const TextStyle(color: Colors.red),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _students.isEmpty
                ? Center(
                    child: Text(
                      widget.user.role == 'Teacher'
                          ? 'No scheduled first-period class for this date.'
                          : widget.overrideMode
                          ? 'No existing attendance records for this class, subject, and date.'
                          : 'No students in this class.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _students.length,
                    itemBuilder: (context, index) {
                      final student = _students[index];
                      final id = student['id']! as int;
                      final name = student['full_name'] as String? ?? 'Student';
                      final roll = student['roll_number'] as String? ?? '';
                      final currentStatus = _statuses[id] ?? 'Present';
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Text(name[0].toUpperCase()),
                          ),
                          title: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text('Roll: $roll'),
                          trailing: DropdownButton<String>(
                            value: currentStatus,
                            items: const [
                              DropdownMenuItem(
                                value: 'Present',
                                child: Text('Present'),
                              ),
                              DropdownMenuItem(
                                value: 'Absent',
                                child: Text('Absent'),
                              ),
                              DropdownMenuItem(
                                value: 'Late',
                                child: Text('Late'),
                              ),
                              DropdownMenuItem(
                                value: 'Leave',
                                child: Text('Leave'),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _statuses[id] = v);
                              }
                            },
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
