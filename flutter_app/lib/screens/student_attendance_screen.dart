import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class StudentAttendanceScreen extends StatefulWidget {
  const StudentAttendanceScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<StudentAttendanceScreen> createState() =>
      _StudentAttendanceScreenState();
}

class _StudentAttendanceScreenState extends State<StudentAttendanceScreen> {
  List<Map<String, Object?>> _entries = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await widget.repository.getStudentAttendance(widget.user);
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Color _statusColor(String status) => switch (status) {
    'Present' => Colors.green,
    'Late' => Colors.orange,
    'Leave' => Colors.blue,
    _ => Colors.red,
  };

  @override
  Widget build(BuildContext context) {
    final present = _entries.where((e) => e['status'] == 'Present').length;
    final total = _entries.length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Attendance'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _entries.isEmpty
          ? const Center(child: Text('No attendance records yet.'))
          : Column(
              children: [
                Card(
                  margin: const EdgeInsets.all(16),
                  child: ListTile(
                    leading: const Icon(Icons.fact_check_rounded),
                    title: Text('$present present day(s)'),
                    subtitle: Text('$total attendance record(s)'),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      itemCount: _entries.length,
                      itemBuilder: (context, index) {
                        final entry = _entries[index];
                        final status = entry['status'] as String? ?? 'Absent';
                        return Card(
                          child: ListTile(
                            leading: const Icon(Icons.event_available_rounded),
                            title: Text(
                              '${entry['grade']}-${entry['section']} · '
                              '${entry['subject'] ?? 'Class'}',
                            ),
                            subtitle: Text(entry['attendance_date']! as String),
                            trailing: Chip(
                              label: Text(status),
                              labelStyle: TextStyle(
                                color: _statusColor(status),
                                fontWeight: FontWeight.w700,
                              ),
                              side: BorderSide(
                                color: _statusColor(status)
                                    .withValues(alpha: .35),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
