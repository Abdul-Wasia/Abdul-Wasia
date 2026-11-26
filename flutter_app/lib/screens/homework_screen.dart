import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data_repository.dart';
import '../local_database.dart';

class HomeworkScreen extends StatefulWidget {
  const HomeworkScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<HomeworkScreen> createState() => _HomeworkScreenState();
}

class _HomeworkScreenState extends State<HomeworkScreen> {
  List<Map<String, Object?>> _homework = [];
  bool _loading = true;
  String? _error;

  bool get _isTeacher =>
      const {'Teacher', 'IT_Admin', 'Principal', 'FA'}.contains(
        widget.user.role,
      );
  bool get _isStudent => widget.user.role == 'Student';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.repository.getHomework(widget.user);
      if (!mounted) return;
      setState(() {
        _homework = rows;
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

  Future<void> _createHomework() async {
    final gradeCtrl = TextEditingController();
    final sectionCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final dueCtrl = TextEditingController(
      text: DateTime.now()
          .add(const Duration(days: 7))
          .toIso8601String()
          .substring(0, 10),
    );
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Homework'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description'),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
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
                controller: dueCtrl,
                decoration: const InputDecoration(
                  labelText: 'Due date (YYYY-MM-DD)',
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
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created != true || !mounted) return;
    try {
      await widget.repository.createHomework(
        widget.user,
        grade: gradeCtrl.text.trim(),
        section: sectionCtrl.text.trim(),
        subject: subjectCtrl.text.trim(),
        title: titleCtrl.text,
        description: descCtrl.text,
        dueDate: dueCtrl.text.trim(),
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Homework created.')),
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

  Future<void> _submitHomework(Map<String, Object?> item) async {
    final id = item['id'] as int?;
    if (id == null) return;
    final contentCtrl = TextEditingController();
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Submit · ${item['title']}'),
        content: TextField(
          controller: contentCtrl,
          decoration: const InputDecoration(
            labelText: 'Your answer / notes',
          ),
          maxLines: 4,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (submitted != true || !mounted) return;
    try {
      await widget.repository.submitHomework(
        widget.user,
        homeworkId: id,
        content: contentCtrl.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Homework submitted.')),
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

  Future<void> _deleteHomework(Map<String, Object?> item) async {
    final id = item['id'] as int?;
    if (id == null) return;
    try {
      await widget.repository.deleteHomework(widget.user, id);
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
      appBar: AppBar(title: const Text('Homework')),
      floatingActionButton: _isTeacher
          ? FloatingActionButton.extended(
              onPressed: _createHomework,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Assign'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _homework.isEmpty
          ? const Center(child: Text('No homework assigned.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _homework.length,
                itemBuilder: (context, index) {
                  final item = _homework[index];
                  final submissions = item['submission_count'] ?? 0;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.edit_note_rounded,
                                color: Colors.orange,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item['title'] as String? ?? 'Untitled',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              Chip(
                                label: Text('Due ${item['due_date'] ?? '-'}'),
                              ),
                            ],
                          ),
                          if ((item['description'] as String? ?? '')
                              .isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(item['description'] as String),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            '${item['subject']} · Grade ${item['grade']}'
                            '${item['section']} · ${item['teacher_name'] ?? ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: SchoolColors.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(
                                '$submissions submission(s)',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Spacer(),
                              if (_isStudent)
                                FilledButton.tonal(
                                  onPressed: () => _submitHomework(item),
                                  child: const Text('Submit'),
                                ),
                              if (_isTeacher)
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                  onPressed: () => _deleteHomework(item),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
