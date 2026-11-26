import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class SchoolsScreen extends StatefulWidget {
  const SchoolsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<SchoolsScreen> createState() => _SchoolsScreenState();
}

class _SchoolsScreenState extends State<SchoolsScreen> {
  List<Map<String, Object?>> _schools = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final schools = await widget.repository.getSchools(widget.user);
      if (!mounted) return;
      setState(() {
        _schools = schools;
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

  Future<void> _toggleSchool(Map<String, Object?> school) async {
    try {
      final id = school['id']! as int;
      final status = school['status'] as String? ?? 'Active';
      final newStatus = status == 'Active' ? 'Inactive' : 'Active';
      await widget.repository.setSchoolActive(
        widget.user,
        schoolId: id,
        active: newStatus == 'Active',
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Demo School'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _schools.isEmpty
          ? const Center(child: Text('No schools found.'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _schools.length,
              itemBuilder: (context, index) {
                final school = _schools[index];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.apartment_rounded),
                    title: Text(
                      school['name'] as String? ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      '${school['code']}  ·  ${school['address']}  ·  ${school['status']}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${school['student_count'] ?? 0} students · ${school['teacher_count'] ?? 0} teachers',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          icon: Icon(
                            school['status'] == 'Active'
                                ? Icons.block_rounded
                                : Icons.check_circle_rounded,
                          ),
                          onPressed: () => _toggleSchool(school),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
