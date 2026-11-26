import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class SubjectsScreen extends StatefulWidget {
  const SubjectsScreen({
    required this.repository,
    required this.user,
    required this.gradeName,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;
  final String gradeName;

  @override
  State<SubjectsScreen> createState() => _SubjectsScreenState();
}

class _SubjectsScreenState extends State<SubjectsScreen> {
  List<Map<String, Object?>> _subjects = [];
  bool _loading = true;
  String? _error;

  bool get _canManage =>
      const {'IT_Admin', 'Principal', 'FA'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final subjects = await widget.repository.getSubjects(
        widget.user,
        gradeName: widget.gradeName,
      );
      if (!mounted) return;
      setState(() {
        _subjects = subjects;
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

  Future<void> _createSubject() async {
    final gradeCtrl = TextEditingController(text: widget.gradeName);
    final nameCtrl = TextEditingController();
    final typeCtrl = TextEditingController(text: 'Theory');
    final descCtrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Subject'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.gradeName == 'All Grades')
                TextField(
                  controller: gradeCtrl,
                  decoration: const InputDecoration(labelText: 'Grade'),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Subject name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: typeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Type (Theory/Practical)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description'),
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

    if (result != true || !mounted) return;
    try {
      await widget.repository.createSubject(
        widget.user,
        gradeName: gradeCtrl.text,
        subjectName: nameCtrl.text,
        type: typeCtrl.text,
        description: descCtrl.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Subject created.')),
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
        title: Text('Subjects · ${widget.gradeName}'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _createSubject,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add subject'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _subjects.isEmpty
          ? const Center(child: Text('No subjects found.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _subjects.length,
                itemBuilder: (context, index) {
                  final subject = _subjects[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.menu_book_rounded),
                      title: Text(
                        subject['subject_name'] as String? ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${subject['type']} · ${subject['grade_name']}'
                        '${(subject['description'] as String? ?? '').isEmpty ? '' : ' · ${subject['description']}'}',
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
