import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class ReportCardsScreen extends StatefulWidget {
  const ReportCardsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<ReportCardsScreen> createState() => _ReportCardsScreenState();
}

class _ReportCardsScreenState extends State<ReportCardsScreen> {
  List<Map<String, Object?>> _results = [];
  bool _loading = true;
  String? _error;
  final _studentIdCtrl = TextEditingController();

  bool get _isStudent => widget.user.role == 'Student';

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
      final results = await widget.repository.getExamResults(widget.user);
      if (!mounted) return;
      setState(() {
        _results = results;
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

  List<Map<String, Object?>> get _visibleResults {
    if (_isStudent) return _results;
    final id = int.tryParse(_studentIdCtrl.text.trim());
    if (id == null) return const [];
    return _results.where((r) => r['student_user_id'] == id).toList();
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

  Color _gradeColor(int marks, int total) {
    if (total == 0) return Colors.grey;
    final pct = marks / total * 100;
    if (pct >= 80) return Colors.green;
    if (pct >= 65) return Colors.blue;
    if (pct >= 50) return Colors.orange;
    return Colors.red;
  }

  @override
  Widget build(BuildContext context) {
    final results = _visibleResults;
    final totalMarks = results.fold<int>(
      0,
      (sum, r) => sum + ((r['marks_hundredths'] as num?)?.toInt() ?? 0),
    );
    final totalPossible = results.fold<int>(
      0,
      (sum, r) => sum + ((r['total_hundredths'] as num?)?.toInt() ?? 0),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Report Card'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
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
                      decoration: const InputDecoration(
                        labelText: 'Student user ID',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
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
          if (_loading) const Expanded(child: Center(child: CircularProgressIndicator())),
          if (_error != null) Expanded(child: Center(child: Text('Error: $_error'))),
          if (!_loading && _error == null)
            Expanded(
              child: results.isEmpty
                  ? Center(
                      child: Text(
                        _isStudent
                            ? 'No published results yet.'
                            : 'Enter a student ID to view their report card.',
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (totalPossible > 0)
                          Card(
                            color: Colors.blue.shade50,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Overall',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '${(totalMarks / 100).toStringAsFixed(1)} / '
                                    '${(totalPossible / 100).toStringAsFixed(1)} · '
                                    '${_gradeLabel(totalMarks, totalPossible)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ...results.map((result) {
                          final marks =
                              (result['marks_hundredths'] as num?)?.toInt() ?? 0;
                          final total =
                              (result['total_hundredths'] as num?)?.toInt() ?? 0;
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(
                                child: Text(
                                  () {
                                    final subject =
                                        result['subject'] as String? ?? '?';
                                    return subject.isEmpty
                                        ? '?'
                                        : subject[0].toUpperCase();
                                  }(),
                                ),
                              ),
                              title: Text(
                                result['subject'] as String? ?? '',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              subtitle: Text(
                                '${result['exam_type']} · ${result['exam_date']}'
                                '${_isStudent ? '' : ' · ${result['student_name']}'}',
                              ),
                              trailing: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    '${(marks / 100).toStringAsFixed(1)} / '
                                    '${(total / 100).toStringAsFixed(1)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    _gradeLabel(marks, total),
                                    style: TextStyle(
                                      color: _gradeColor(marks, total),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}
