import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class FeesScreen extends StatefulWidget {
  const FeesScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen> {
  List<Map<String, Object?>> _fees = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final fees = await widget.repository.getFees(widget.user);
      if (!mounted) return;
      setState(() {
        _fees = fees;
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

  Future<void> _createFee() async {
    final studentCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final amountCtrl = TextEditingController();
    final dueCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Fee Charge'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: studentCtrl,
                decoration: const InputDecoration(labelText: 'Student user ID'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                decoration: const InputDecoration(labelText: 'Amount (minor units, e.g. cents)'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dueCtrl,
                decoration: const InputDecoration(labelText: 'Due date (YYYY-MM-DD)'),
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
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, {
              'student': int.tryParse(studentCtrl.text) ?? 0,
              'title': titleCtrl.text,
              'amount': int.tryParse(amountCtrl.text) ?? 0,
              'due': dueCtrl.text,
              'desc': descCtrl.text,
            }),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (result == null || !mounted) return;

    try {
      await widget.repository.createFeeCharge(
        widget.user,
        studentUserId: result['student'],
        title: result['title'],
        amountMinor: result['amount'],
        dueDate: result['due'],
        description: result['desc'],
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fee charge created.')),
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
        title: const Text('Fees'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: widget.user.role == 'Finance' ||
              widget.user.role == 'IT_Admin' ||
              widget.user.role == 'Principal'
          ? FloatingActionButton.extended(
              onPressed: _createFee,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add charge'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error'))
              : _fees.isEmpty
                  ? const Center(child: Text('No fee records.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _fees.length,
                      itemBuilder: (context, index) {
                        final fee = _fees[index];
                        final balance = (fee['amount_minor'] as int? ?? 0) - (fee['paid_minor'] as int? ?? 0);
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                (fee['student_name'] as String? ?? 'S')[0].toUpperCase(),
                              ),
                            ),
                            title: Text(
                              fee['title'] as String? ?? '',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              '${fee['student_name']} · Due ${fee['due_date']}',
                            ),
                            trailing: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  '${(fee['amount_minor'] as int? ?? 0) / 100}'.replaceAllMapped(RegExp(r'(\d+)(\d{3})'), (m) => '${m[1]},${m[2]}'),
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  'Balance: ${(balance / 100).toStringAsFixed(2)}',
                                  style: TextStyle(
                                    color: balance > 0 ? Colors.red : Colors.green,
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
}
