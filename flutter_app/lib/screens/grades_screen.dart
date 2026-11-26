import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';
import 'sections_screen.dart';
import 'subjects_screen.dart';

class GradesScreen extends StatefulWidget {
  const GradesScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen> {
  List<Map<String, Object?>> _grades = [];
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
      final grades = await widget.repository.getGrades(widget.user);
      if (!mounted) return;
      setState(() {
        _grades = grades;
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

  Future<void> _createGrade() async {
    final nameCtrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Grade'),
        content: TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Grade name (e.g. 6 or Grade 6)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, nameCtrl.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (result == null || !mounted || result.trim().isEmpty) return;

    try {
      await widget.repository.createGrade(widget.user, result);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Grade created.')),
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

  Future<void> _openSections(Map<String, Object?> grade) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => SectionsScreen(
          repository: widget.repository,
          user: widget.user,
          gradeName: grade['name'] as String? ?? '',
        ),
      ),
    );
    await _load();
  }

  Future<void> _openSubjects(Map<String, Object?> grade) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => SubjectsScreen(
          repository: widget.repository,
          user: widget.user,
          gradeName: grade['name'] as String? ?? '',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Grades & Classes'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _createGrade,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add grade'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _grades.isEmpty
          ? const Center(child: Text('No grades found.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _grades.length,
                itemBuilder: (context, index) {
                  final grade = _grades[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.class_rounded),
                      title: Text(
                        grade['name'] as String? ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text('${grade['section_count']} section(s)'),
                      onTap: () => _openSections(grade),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'sections') _openSections(grade);
                          if (value == 'subjects') _openSubjects(grade);
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(
                            value: 'sections',
                            child: Text('View sections'),
                          ),
                          PopupMenuItem(
                            value: 'subjects',
                            child: Text('View subjects'),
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
