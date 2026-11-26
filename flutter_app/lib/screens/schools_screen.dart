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

  Future<void> _toggleSchool(Map<String, Object?> school) async {
    try {
      final id = school['id']! as int;
      final isActive = (school['active'] as num? ?? 1) != 0;
      await widget.repository.setSchoolActive(
        widget.user,
        schoolId: id,
        active: !isActive,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _createSchool() async {
    final name = TextEditingController();
    final code = TextEditingController();
    final address = TextEditingController();
    final adminUsername = TextEditingController();
    final adminName = TextEditingController();
    final adminPassword = TextEditingController();
    final expiry = DateTime.now().add(const Duration(days: 365));
    final expiryDate = TextEditingController(
      text:
          '${expiry.year.toString().padLeft(4, '0')}-${expiry.month.toString().padLeft(2, '0')}-${expiry.day.toString().padLeft(2, '0')}',
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Provision school'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'School name'),
                ),
                TextField(
                  controller: code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'School code'),
                ),
                TextField(
                  controller: address,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const Divider(height: 28),
                TextField(
                  controller: adminUsername,
                  decoration: const InputDecoration(
                    labelText: 'School Admin SchoolSync ID',
                  ),
                ),
                TextField(
                  controller: adminName,
                  decoration: const InputDecoration(
                    labelText: 'School Admin full name',
                  ),
                ),
                TextField(
                  controller: adminPassword,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Temporary password (8+ characters)',
                  ),
                ),
                TextField(
                  controller: expiryDate,
                  keyboardType: TextInputType.datetime,
                  decoration: const InputDecoration(
                    labelText: 'Access expires on (YYYY-MM-DD)',
                  ),
                ),
              ],
            ),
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
    if (result != true || !mounted) {
      name.dispose();
      code.dispose();
      address.dispose();
      adminUsername.dispose();
      adminName.dispose();
      adminPassword.dispose();
      expiryDate.dispose();
      return;
    }
    try {
      await widget.repository.createSchool(
        widget.user,
        name: name.text,
        code: code.text,
        address: address.text,
        adminUsername: adminUsername.text,
        adminName: adminName.text,
        adminPassword: adminPassword.text,
        subscriptionExpiresOn: expiryDate.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('School and administrator created.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      name.dispose();
      code.dispose();
      address.dispose();
      adminUsername.dispose();
      adminName.dispose();
      adminPassword.dispose();
      expiryDate.dispose();
    }
  }

  Future<void> _extendAccess(Map<String, Object?> school) async {
    final days = TextEditingController(text: '365');
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Extend ${school['name']} access'),
        content: TextField(
          controller: days,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Additional days (1-3650)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, int.tryParse(days.text)),
            child: const Text('Extend'),
          ),
        ],
      ),
    );
    days.dispose();
    if (result == null || !mounted) return;
    try {
      final newExpiry = await widget.repository.extendSchoolAccess(
        widget.user,
        schoolId: school['id']! as int,
        extensionDays: result,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Access extended through $newExpiry.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _editSchool(Map<String, Object?> school) async {
    final name = TextEditingController(text: school['name'] as String? ?? '');
    final address = TextEditingController(
      text: school['address'] as String? ?? '',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit school details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'School name'),
            ),
            TextField(
              controller: address,
              decoration: const InputDecoration(labelText: 'Address'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) {
      name.dispose();
      address.dispose();
      return;
    }
    try {
      await widget.repository.updateSchool(
        widget.user,
        schoolId: school['id']! as int,
        name: name.text,
        code: school['code'] as String? ?? '',
        address: address.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('School updated.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      name.dispose();
      address.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Schools'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: widget.user.isPlatformAdmin
          ? FloatingActionButton.extended(
              onPressed: _createSchool,
              icon: const Icon(Icons.add_business_rounded),
              label: const Text('Add school'),
            )
          : null,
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
                      '${school['code']}  ·  ${school['address']}  ·  ${school['status']}'
                      '${school['subscription_expires_on'] == null ? '' : '  ·  Expires ${school['subscription_expires_on']}'}'
                      '\n${school['student_count'] ?? 0} students · ${school['teacher_count'] ?? 0} teachers',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.user.isPlatformAdmin)
                          IconButton(
                            tooltip: 'Edit school details',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _editSchool(school),
                          ),
                        if (widget.user.isPlatformAdmin)
                          IconButton(
                            tooltip: 'Extend access',
                            icon: const Icon(Icons.event_available_rounded),
                            onPressed: () => _extendAccess(school),
                          ),
                        IconButton(
                          icon: Icon(
                            (school['active'] as num? ?? 1) != 0
                                ? Icons.block_rounded
                                : Icons.check_circle_rounded,
                          ),
                          onPressed:
                              school['code'] == 'DEMO' &&
                                  (school['active'] as num? ?? 1) != 0
                              ? null
                              : () => _toggleSchool(school),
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
