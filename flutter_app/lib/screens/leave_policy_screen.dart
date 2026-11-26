import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class LeavePolicyScreen extends StatefulWidget {
  const LeavePolicyScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<LeavePolicyScreen> createState() => _LeavePolicyScreenState();
}

class _LeavePolicyScreenState extends State<LeavePolicyScreen> {
  final _studentThreshold = TextEditingController();
  final _permanentAllowance = TextEditingController();
  final _contractAllowance = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _studentThreshold.dispose();
    _permanentAllowance.dispose();
    _contractAllowance.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final policy = await widget.repository.getSchoolLeavePolicy(widget.user);
      if (!mounted) return;
      setState(() {
        _studentThreshold.text =
            '${policy['student_fa_threshold_days'] ?? 2}';
        _permanentAllowance.text =
            '${policy['permanent_teacher_annual_days'] ?? 20}';
        _contractAllowance.text =
            '${policy['contract_teacher_annual_days'] ?? 10}';
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _save() async {
    final values = [
      int.tryParse(_studentThreshold.text.trim()),
      int.tryParse(_permanentAllowance.text.trim()),
      int.tryParse(_contractAllowance.text.trim()),
    ];
    if (values.any((days) => days == null || days < 0 || days > 366)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter whole numbers between 0 and 366 days.'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.repository.saveSchoolLeavePolicy(
        widget.user,
        studentFaThresholdDays: values[0]!,
        permanentTeacherAnnualDays: values[1]!,
        contractTeacherAnnualDays: values[2]!,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Leave policy saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _daysField(String label, TextEditingController controller) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        suffixText: 'days',
        border: const OutlineInputBorder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Leave Management Policy')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text('Error: $_error'))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Set school leave thresholds. Teacher annual allowances are '
                'also applied to the matching payroll profiles.',
              ),
              const SizedBox(height: 20),
              _daysField('Student FA threshold', _studentThreshold),
              const SizedBox(height: 12),
              _daysField(
                'Permanent teacher annual allowance',
                _permanentAllowance,
              ),
              const SizedBox(height: 12),
              _daysField(
                'Contract teacher annual allowance',
                _contractAllowance,
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_rounded),
                  label: Text(_saving ? 'Saving...' : 'Save policy'),
                ),
              ),
            ],
          ),
  );
}
