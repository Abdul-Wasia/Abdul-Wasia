import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class UsersScreen extends StatefulWidget {
  const UsersScreen({required this.repository, required this.user, super.key});

  final DataRepository repository;
  final LocalUser user;

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  List<Map<String, Object?>> _users = [];
  bool _loading = true;
  String? _error;
  String? _filterRole;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final users = await widget.repository.getUsers(
        widget.user,
        role: _filterRole,
      );
      if (!mounted) return;
      setState(() {
        _users = users;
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

  Future<void> _createUser() async {
    final usernameCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    String? selectedRole;

    final roles = const [
      'IT_Admin',
      'Principal',
      'Finance',
      'FA',
      'Teacher',
      'Student',
    ];

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Create Account'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: usernameCtrl,
                  decoration: const InputDecoration(labelText: 'SchoolSync ID'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passwordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Password'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(labelText: 'Phone'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Role'),
                  initialValue: selectedRole,
                  items: roles
                      .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                      .toList(),
                  onChanged: (v) => setState(() => selectedRole = v),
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
              onPressed: selectedRole == null
                  ? null
                  : () => Navigator.pop(context, {
                      'username': usernameCtrl.text,
                      'password': passwordCtrl.text,
                      'user_type': selectedRole!,
                      'name': nameCtrl.text,
                      'email': emailCtrl.text.isEmpty ? null : emailCtrl.text,
                      'phone': phoneCtrl.text.isEmpty ? null : phoneCtrl.text,
                    }),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;

    try {
      await widget.repository.createAccount(
        widget.user,
        username: result['username'],
        password: result['password'],
        role: result['user_type'],
        name: result['name'],
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Account created.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _toggleUser(Map<String, Object?> account) async {
    try {
      final id = account['id']! as int;
      final isActive = account['is_active'] as bool? ?? true;
      await widget.repository.toggleUser(
        widget.user,
        userId: id,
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('School Accounts'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createUser,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Create account'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: DropdownButtonFormField<String>(
              decoration: const InputDecoration(
                labelText: 'Filter by role',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: null, child: Text('All roles')),
                DropdownMenuItem(value: 'IT_Admin', child: Text('IT Admin')),
                DropdownMenuItem(value: 'Principal', child: Text('Principal')),
                DropdownMenuItem(value: 'Finance', child: Text('Finance')),
                DropdownMenuItem(value: 'FA', child: Text('Faculty Advisor')),
                DropdownMenuItem(value: 'Teacher', child: Text('Teacher')),
                DropdownMenuItem(value: 'Student', child: Text('Student')),
              ],
              initialValue: _filterRole,
              onChanged: (v) {
                setState(() => _filterRole = v);
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text('Error: $_error'))
                : _users.isEmpty
                ? const Center(child: Text('No accounts found.'))
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _users.length,
                    itemBuilder: (context, index) {
                      final account = _users[index];
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            child: Text(
                              (account['username'] as String? ?? 'U')[0]
                                  .toUpperCase(),
                            ),
                          ),
                          title: Text(
                            account['full_name'] as String? ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            '${account['username']}  ·  ${account['user_type']}  ·  ${account['is_active'] == true ? 'Active' : 'Inactive'}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit),
                                onPressed: () {},
                              ),
                              IconButton(
                                icon: Icon(
                                  account['is_active'] == true
                                      ? Icons.block_rounded
                                      : Icons.check_circle_rounded,
                                ),
                                onPressed: () => _toggleUser(account),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
