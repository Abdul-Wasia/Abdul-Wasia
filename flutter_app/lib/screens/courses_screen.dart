import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class CoursesScreen extends StatefulWidget {
  const CoursesScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen> {
  List<Map<String, Object?>> _courses = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final courses = await widget.repository.getCourses(widget.user);
      if (!mounted) return;
      setState(() {
        _courses = courses;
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

  Future<void> _assignCourse() async {
    final gradeCtrl = TextEditingController();
    final sectionCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final teacherCtrl = TextEditingController();
    final periodsCtrl = TextEditingController(text: '1');

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Assign Course'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: gradeCtrl,
                decoration: const InputDecoration(labelText: 'Grade'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: sectionCtrl,
                decoration: const InputDecoration(labelText: 'Section'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: subjectCtrl,
                decoration: const InputDecoration(labelText: 'Subject'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: teacherCtrl,
                decoration: const InputDecoration(labelText: 'Teacher user ID'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: periodsCtrl,
                decoration: const InputDecoration(labelText: 'Weekly periods'),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, {
              'grade': gradeCtrl.text,
              'section': sectionCtrl.text,
              'subject': subjectCtrl.text,
              'teacher_id': int.tryParse(teacherCtrl.text) ?? 0,
              'periods': int.tryParse(periodsCtrl.text) ?? 1,
            }),
            child: const Text('Assign'),
          ),
        ],
      ),
    );

    if (result == null || !mounted) return;

    try {
      await widget.repository.assignCourse(
        widget.user,
        grade: result['grade'],
        section: result['section'],
        subject: result['subject'],
        teacherId: result['teacher_id'],
        weeklyPeriods: result['periods'],
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Course assigned.')),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Course Assignments'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: widget.user.role == 'FA' ||
              widget.user.role == 'Principal' ||
              widget.user.role == 'IT_Admin'
          ? FloatingActionButton.extended(
              onPressed: _assignCourse,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Assign'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error'))
              : _courses.isEmpty
                  ? const Center(child: Text('No course assignments.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _courses.length,
                      itemBuilder: (context, index) {
                        final course = _courses[index];
                        return Card(
                          child: ListTile(
                            leading: const Icon(Icons.menu_book_rounded),
                            title: Text(
                              course['subject'] as String? ?? '',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              '${course['grade']}-${course['section']} · ${course['teacher_name']} · ${course['weekly_periods']} periods/week',
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
