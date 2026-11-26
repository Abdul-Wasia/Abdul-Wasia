import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class PayrollScreen extends StatefulWidget {
  const PayrollScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  List<Map<String, Object?>> _payroll = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final payroll = await widget.repository.getRecords(
        widget.user,
        'Payroll',
      );
      if (!mounted) return;
      setState(() {
        _payroll = payroll;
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

  Future<void> _createPayroll() async {
    final teacherCtrl = TextEditingController();
    final monthCtrl = TextEditingController();
    final amountCtrl = TextEditingController();

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Payroll Item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: teacherCtrl,
                decoration: const InputDecoration(labelText: 'Teacher user ID'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: monthCtrl,
                decoration: const InputDecoration(labelText: 'Month (YYYY-MM)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                decoration: const InputDecoration(
                  labelText: 'Amount (minor units)',
                ),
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
              'teacher': int.tryParse(teacherCtrl.text) ?? 0,
              'month': monthCtrl.text,
              'amount': int.tryParse(amountCtrl.text) ?? 0,
            }),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (result == null || !mounted) return;

    try {
      await widget.repository.createRecord(
        widget.user,
        type: 'Payroll',
        title: 'Payroll · ${result['month']}',
        details: 'Teacher ID: ${result['teacher']}',
        status: 'Pending',
        ownerUsername: result['teacher'].toString(),
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Payroll item created.')));
      }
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
        title: const Text('Teacher Payroll'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton:
          widget.user.role == 'Finance' ||
              widget.user.role == 'IT_Admin' ||
              widget.user.role == 'Principal'
          ? FloatingActionButton.extended(
              onPressed: _createPayroll,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add item'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _payroll.isEmpty
          ? const Center(child: Text('No payroll records.'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _payroll.length,
              itemBuilder: (context, index) {
                final item = _payroll[index];
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Text(
                        (item['owner_user_id'] as int? ?? 0).toString()[0],
                      ),
                    ),
                    title: Text(
                      'Teacher ${item['owner_user_id']}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      '${item['title']} · Status: ${item['status']}',
                    ),
                    trailing: Text(
                      (item['details'] as String? ?? ''),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
