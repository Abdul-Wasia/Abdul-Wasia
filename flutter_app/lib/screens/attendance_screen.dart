import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  String? _selectedGrade;
  String? _selectedSection;
  String? _selectedDate;
  List<Map<String, Object?>> _students = [];
  Map<int, String> _statuses = {};
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now().toIso8601String().substring(0, 10);
    _loadClasses();
  }

  Future<void> _loadClasses() async {
    try {
      final classes = await widget.repository.getClasses(widget.user);
      if (!mounted) return;
      setState(() {
        _students = [];
        if (classes.isNotEmpty) {
          _selectedGrade = classes.first['grade'] as String;
          _selectedSection = classes.first['section'] as String;
        }
      });
      _loadRoster();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  Future<void> _loadRoster() async {
    if (_selectedGrade == null || _selectedSection == null) return;
    setState(() => _loading = true);
    try {
      final students = await widget.repository.getStudentsInClass(
        widget.user,
        grade: _selectedGrade!,
        section: _selectedSection!,
      );
      if (!mounted) return;
      setState(() {
        _students = students;
        _statuses = {for (var s in students) s['id']! as int: 'Present'};
        _loading = false;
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
        _selectedDate == null)
      return;
    setState(() => _loading = true);
    try {
      await widget.repository.saveStudentAttendance(
        widget.user,
        grade: _selectedGrade!,
        section: _selectedSection!,
        date: _selectedDate!,
        statuses: _statuses,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Attendance saved.')));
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
        title: const Text('Class Attendance'),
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
                        items: const [
                          DropdownMenuItem(value: '6', child: Text('Grade 6')),
                          DropdownMenuItem(value: '7', child: Text('Grade 7')),
                          DropdownMenuItem(value: '8', child: Text('Grade 8')),
                          DropdownMenuItem(value: '9', child: Text('Grade 9')),
                          DropdownMenuItem(
                            value: '10',
                            child: Text('Grade 10'),
                          ),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _selectedGrade = v;
                            _selectedSection = null;
                            _students = [];
                            _statuses = {};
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
                        items: const [
                          DropdownMenuItem(value: 'A', child: Text('A')),
                          DropdownMenuItem(value: 'B', child: Text('B')),
                        ],
                        onChanged: (v) {
                          setState(() => _selectedSection = v);
                          _loadRoster();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Date (YYYY-MM-DD)',
                    border: OutlineInputBorder(),
                  ),
                  controller: TextEditingController(text: _selectedDate),
                  onChanged: (v) => setState(() => _selectedDate = v),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 40,
                  child: FilledButton(
                    onPressed: _loading ? null : _saveAttendance,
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
                ? const Center(child: Text('No students in this class.'))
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
