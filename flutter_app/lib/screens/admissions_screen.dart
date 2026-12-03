import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class AdmissionsScreen extends StatefulWidget {
  const AdmissionsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<AdmissionsScreen> createState() => _AdmissionsScreenState();
}

class _AdmissionsScreenState extends State<AdmissionsScreen> {
  List<Map<String, Object?>> _admissions = [];
  bool _loading = true;
  String? _error;
  String? _statusFilter;
  bool _intakeOpen = false;

  bool get _canManage =>
      const {'IT_Admin', 'GR_Office', 'Principal'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final intakeOpen = await widget.repository.getAdmissionIntakeOpen(
        widget.user,
      );
      final admissions = await widget.repository.getAdmissions(
        widget.user,
        status: _statusFilter,
      );
      if (!mounted) return;
      setState(() {
        _admissions = admissions;
        _intakeOpen = intakeOpen;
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

  Future<void> _toggleIntake() async {
    final nextIsOpen = !_intakeOpen;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(nextIsOpen ? 'Open admissions?' : 'Close admissions?'),
        content: Text(
          nextIsOpen
              ? 'Applicants will be able to submit new applications.'
              : 'Applicants will no longer be able to submit new applications.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(nextIsOpen ? 'Open admissions' : 'Close admissions'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.setAdmissionIntakeOpen(
        widget.user,
        isOpen: nextIsOpen,
      );
      if (!mounted) return;
      setState(() => _intakeOpen = nextIsOpen);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              nextIsOpen
                  ? 'Admission intake opened.'
                  : 'Admission intake closed.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _createAdmission() async {
    final nameCtrl = TextEditingController();
    final guardianCtrl = TextEditingController();
    final gradeCtrl = TextEditingController();
    final sectionCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final dobCtrl = TextEditingController();
    final genderCtrl = TextEditingController();
    final addressCtrl = TextEditingController();

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New Admission Application'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Applicant name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: guardianCtrl,
                decoration: const InputDecoration(labelText: 'Guardian name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: gradeCtrl,
                decoration: const InputDecoration(labelText: 'Applied grade'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: sectionCtrl,
                decoration: const InputDecoration(labelText: 'Applied section'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'Guardian phone'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dobCtrl,
                decoration: const InputDecoration(
                  labelText: 'Date of birth (YYYY-MM-DD)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: genderCtrl,
                decoration: const InputDecoration(labelText: 'Gender'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: addressCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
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
              'name': nameCtrl.text,
              'guardian': guardianCtrl.text,
              'grade': gradeCtrl.text,
              'section': sectionCtrl.text,
              'phone': phoneCtrl.text,
              'dob': dobCtrl.text,
              'gender': genderCtrl.text,
              'address': addressCtrl.text,
            }),
            child: const Text('Submit'),
          ),
        ],
      ),
    );

    if (result == null || !mounted) return;

    try {
      await widget.repository.createAdmission(
        widget.user,
        applicantName: result['name']!,
        guardianName: result['guardian']!,
        appliedGrade: result['grade']!,
        appliedSection: result['section']!,
        guardianPhone: result['phone']!,
        dateOfBirth: result['dob']!,
        gender: result['gender']!,
        address: result['address']!,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Application submitted.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _reviewAdmission(int id, String status) async {
    final noteCtrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Review Admission #$id'),
        content: TextField(
          controller: noteCtrl,
          decoration: const InputDecoration(
            labelText: 'Review note (required for rejection)',
          ),
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, noteCtrl.text),
            child: Text(status),
          ),
        ],
      ),
    );

    if (result == null) return;

    try {
      await widget.repository.reviewAdmission(
        widget.user,
        applicationId: id,
        status: status,
        note: result,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Admission $status.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _enrollAdmission(int id) async {
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final rollCtrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Enroll Admission #$id'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: usernameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Student login ID',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: passwordCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password (min 8 characters)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: rollCtrl,
                decoration: const InputDecoration(labelText: 'Roll number'),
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
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enroll'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) return;
    try {
      await widget.repository.enrollAdmission(
        widget.user,
        applicationId: id,
        username: usernameCtrl.text.trim(),
        password: passwordCtrl.text,
        rollNumber: rollCtrl.text.trim(),
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Student enrolled.')));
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
    const statuses = [
      'Pending Review',
      'Approved',
      'Rejected',
      'Corrections Requested',
      'Enrolled',
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Admissions'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: _canManage && _intakeOpen
          ? FloatingActionButton.extended(
              onPressed: _createAdmission,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Apply'),
            )
          : null,
      body: Column(
        children: [
          if (_canManage)
            Card(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: ListTile(
                leading: Icon(
                  _intakeOpen ? Icons.lock_open_rounded : Icons.lock_rounded,
                  color: _intakeOpen ? Colors.green : Colors.orange,
                ),
                title: Text(
                  'Admission intake ${_intakeOpen ? 'OPEN' : 'CLOSED'}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  _intakeOpen
                      ? 'New applications may be submitted.'
                      : 'New applicant submissions are disabled.',
                ),
                trailing: widget.user.role == 'IT_Admin'
                    ? OutlinedButton(
                        onPressed: _toggleIntake,
                        child: Text(
                          _intakeOpen ? 'Close admissions' : 'Open admissions',
                        ),
                      )
                    : null,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: DropdownButtonFormField<String?>(
              decoration: const InputDecoration(
                labelText: 'Filter by status',
                border: OutlineInputBorder(),
              ),
              initialValue: _statusFilter,
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('All statuses'),
                ),
                ...statuses.map(
                  (s) => DropdownMenuItem<String?>(value: s, child: Text(s)),
                ),
              ],
              onChanged: (v) {
                setState(() => _statusFilter = v);
                _load();
              },
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text('Error: $_error'))
                : _admissions.isEmpty
                ? const Center(child: Text('No admission applications.'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _admissions.length,
                      itemBuilder: (context, index) {
                        final admission = _admissions[index];
                        final id = admission['id']! as int;
                        final name =
                            admission['applicant_name'] as String? ?? '?';
                        final status =
                            admission['status'] as String? ?? 'Pending Review';
                        final canApprove =
                            widget.user.role == 'IT_Admin' ||
                            widget.user.role == 'Principal';
                        final canEnroll = const {
                          'IT_Admin',
                          'GR_Office',
                          'Principal',
                        }.contains(widget.user.role);
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                name.isEmpty ? '?' : name[0].toUpperCase(),
                              ),
                            ),
                            title: Text(
                              name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            subtitle: Text(
                              '${admission['application_ref']} · '
                              '${admission['applied_grade']}-'
                              '${admission['applied_section']}',
                            ),
                            trailing: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _statusColor(status)
                                        .withValues(alpha: .1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    status,
                                    style: TextStyle(
                                      color: _statusColor(status),
                                      fontWeight: FontWeight.w700,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                                if (_canManage) ...[
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (canApprove &&
                                          (status == 'Pending Review' ||
                                              status ==
                                                  'Corrections Requested'))
                                        IconButton(
                                          icon: const Icon(
                                            Icons.check,
                                            color: Colors.green,
                                          ),
                                          onPressed: () =>
                                              _reviewAdmission(id, 'Approved'),
                                        ),
                                      if (canApprove &&
                                          status == 'Pending Review')
                                        IconButton(
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.red,
                                          ),
                                          onPressed: () =>
                                              _reviewAdmission(id, 'Rejected'),
                                        ),
                                      if (status == 'Pending Review')
                                        IconButton(
                                          icon: const Icon(
                                            Icons.edit,
                                            color: Colors.orange,
                                          ),
                                          onPressed: () => _reviewAdmission(
                                            id,
                                            'Corrections Requested',
                                          ),
                                        ),
                                      if (canEnroll && status == 'Approved')
                                        IconButton(
                                          icon: const Icon(
                                            Icons.person_add_alt_1,
                                            color: Colors.blue,
                                          ),
                                          onPressed: () => _enrollAdmission(id),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'Approved':
        return Colors.green;
      case 'Rejected':
        return Colors.red;
      case 'Corrections Requested':
        return Colors.orange;
      case 'Enrolled':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }
}
