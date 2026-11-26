import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class CertificatesScreen extends StatefulWidget {
  const CertificatesScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<CertificatesScreen> createState() => _CertificatesScreenState();
}

class _CertificatesScreenState extends State<CertificatesScreen> {
  static const _types = [
    'Bonafide Certificate',
    'Character Certificate',
    'Transfer Certificate',
    'Leaving Certificate',
  ];

  List<Map<String, Object?>> _certificates = [];
  bool _loading = true;
  String? _error;

  bool get _canIssue =>
      const {'IT_Admin', 'GR_Office', 'Principal', 'FA'}.contains(
        widget.user.role,
      );

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final certificates = await widget.repository.getCertificates(widget.user);
      if (!mounted) return;
      setState(() {
        _certificates = certificates;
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

  Future<void> _issueCertificate() async {
    final studentCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    String type = _types.first;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Issue Certificate'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: studentCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Student user ID',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: _types
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t)),
                      )
                      .toList(),
                  onChanged: (v) => setDialogState(() => type = v ?? type),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Note'),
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
              child: const Text('Issue'),
            ),
          ],
        ),
      ),
    );
    if (result != true || !mounted) return;
    final studentId = int.tryParse(studentCtrl.text.trim());
    if (studentId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid student ID.')),
      );
      return;
    }
    try {
      await widget.repository.issueCertificate(
        widget.user,
        studentUserId: studentId,
        certificateType: type,
        note: noteCtrl.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Certificate issued.')),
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

  Future<void> _verifyCertificate() async {
    final serialCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Verify Certificate'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: serialCtrl,
              decoration: const InputDecoration(labelText: 'Serial number'),
            ),
            const SizedBox(height: 12),
            FutureBuilder<Map<String, Object?>?>(
              future: widget.repository.verifyCertificate(serialCtrl.text),
              builder: (context, snapshot) {
                if (!snapshot.hasData) {
                  return const Text('Enter a serial number to verify.');
                }
                final data = snapshot.data;
                if (data == null) return const Text('No certificate found.');
                return Text(
                  '${data['student_name']} · ${data['certificate_type']}\n'
                  'Issued ${data['issued_date']} · ${data['status']}',
                );
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _markCollected(int id) async {
    try {
      await widget.repository.markCertificateCollected(widget.user, id);
      await _load();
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
        title: const Text('Certificates'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            tooltip: 'Verify certificate',
            icon: const Icon(Icons.qr_code_rounded),
            onPressed: _verifyCertificate,
          ),
        ],
      ),
      floatingActionButton: _canIssue
          ? FloatingActionButton.extended(
              onPressed: _issueCertificate,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Issue'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _certificates.isEmpty
          ? const Center(child: Text('No certificates.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _certificates.length,
                itemBuilder: (context, index) {
                  final cert = _certificates[index];
                  final status = cert['status'] as String? ?? 'Issued';
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.verified_rounded),
                      title: Text(
                        cert['student_name'] as String? ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${cert['certificate_type']} · '
                        '${cert['issued_date']} · ${cert['serial_no']}',
                      ),
                      trailing: _canIssue && status != 'Collected'
                          ? TextButton(
                              onPressed: () =>
                                  _markCollected(cert['id']! as int),
                              child: const Text('Collected'),
                            )
                          : Chip(label: Text(status)),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
