import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class SectionsScreen extends StatefulWidget {
  const SectionsScreen({
    required this.repository,
    required this.user,
    required this.gradeName,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;
  final String gradeName;

  @override
  State<SectionsScreen> createState() => _SectionsScreenState();
}

class _SectionsScreenState extends State<SectionsScreen> {
  List<Map<String, Object?>> _sections = [];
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
      final sections = await widget.repository.getSections(
        widget.user,
        gradeName: widget.gradeName,
      );
      if (!mounted) return;
      setState(() {
        _sections = sections;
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

  Future<void> _createSection() async {
    final gradeCtrl = TextEditingController(text: widget.gradeName);
    final nameCtrl = TextEditingController();
    final capacityCtrl = TextEditingController(text: '40');
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Section'),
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
                decoration: const InputDecoration(
                  labelText: 'Section name (e.g. A)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: capacityCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Capacity'),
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
      await widget.repository.createSection(
        widget.user,
        gradeName: gradeCtrl.text,
        name: nameCtrl.text,
        capacity: int.tryParse(capacityCtrl.text.trim()) ?? 40,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Section created.')),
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
        title: Text('Sections · ${widget.gradeName}'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _createSection,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add section'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _sections.isEmpty
          ? const Center(child: Text('No sections found.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _sections.length,
                itemBuilder: (context, index) {
                  final section = _sections[index];
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.group_rounded),
                      title: Text(
                        section['name'] as String? ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        'Grade ${section['grade_name']} · '
                        '${section['student_count']} student(s) · '
                        'capacity ${section['capacity']}',
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
