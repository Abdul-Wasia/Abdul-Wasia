import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class ExamResultsScreen extends StatefulWidget {
  const ExamResultsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<ExamResultsScreen> createState() => _ExamResultsScreenState();
}

class _ExamResultsScreenState extends State<ExamResultsScreen> {
  List<Map<String, Object?>> _results = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await widget.repository.getExamResults(widget.user);
      if (!mounted) return;
      setState(() {
        _results = results;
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

  String _gradeLabel(int marks, int total) {
    if (total == 0) return '-';
    final pct = marks / total * 100;
    if (pct >= 80) return 'A';
    if (pct >= 65) return 'B';
    if (pct >= 50) return 'C';
    if (pct >= 40) return 'D';
    return 'F';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Exam Results'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error'))
              : _results.isEmpty
                  ? const Center(child: Text('No exam results.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final result = _results[index];
                        final marks = (result['marks_hundredths'] as int? ?? 0) / 100;
                        final total = (result['total_hundredths'] as int? ?? 0) / 100;
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                (result['student_name'] as String? ?? 'S')[0].toUpperCase(),
                              ),
                            ),
                            title: Text(
                              result['student_name'] as String? ?? '',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              '${result['subject']} · ${result['exam_type']} · ${result['exam_date']}',
                            ),
                            trailing: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${marks.toStringAsFixed(0)} / ${total.toStringAsFixed(0)}',
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  _gradeLabel(
                                    (result['marks_hundredths'] as int? ?? 0),
                                    (result['total_hundredths'] as int? ?? 0),
                                  ),
                                  style: TextStyle(
                                    color: _gradeColor(
                                      (result['marks_hundredths'] as int? ?? 0),
                                      (result['total_hundredths'] as int? ?? 0),
                                    ),
                                    fontWeight: FontWeight.w700,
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

  Color _gradeColor(int marks, int total) {
    if (total == 0) return Colors.grey;
    final pct = marks / total * 100;
    if (pct >= 80) return Colors.green;
    if (pct >= 65) return Colors.blue;
    if (pct >= 50) return Colors.orange;
    return Colors.red;
  }
}
