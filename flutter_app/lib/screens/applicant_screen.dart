import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api_service.dart';
import 'live_workspace.dart' show NativeApiField;

/// Native applicant workflow. Its private-code session is separate from staff
/// authorization, just as it is on the original public admission website.
class ApplicantScreen extends StatefulWidget {
  const ApplicantScreen({super.key, required this.api, this.schoolCode = ''});
  final ApiService api;
  final String schoolCode;
  @override
  State<ApplicantScreen> createState() => _ApplicantScreenState();
}

class _ApplicantScreenState extends State<ApplicantScreen> {
  static const path = '/api/mobile/public/admissions';
  late final school = TextEditingController(text: widget.schoolCode);
  final reference = TextEditingController();
  final accessCode = TextEditingController();
  final form = GlobalKey<FormState>();
  final values = <String, dynamic>{};
  final files = <String, ({String name, Uint8List bytes})>{};
  Map<String, dynamic>? intake;
  Map<String, dynamic>? status;
  Map<String, dynamic>? confirmation;
  String? error;
  bool busy = false;
  int tab = 0;

  @override
  void dispose() {
    school.dispose();
    reference.dispose();
    accessCode.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loadSchool() => run(() async {
    if (school.text.trim().isEmpty) {
      throw ApiException('Enter your school code.');
    }
    final result = await widget.api.getJson(
      path,
      query: {'school_code': school.text.trim()},
    );
    if (mounted) {
      setState(() {
        intake = result;
        status = null;
        confirmation = null;
        files.clear();
        values.clear();
      });
    }
  });

  Future<void> apply() async {
    if (!form.currentState!.validate()) return;
    form.currentState!.save();
    await run(() async {
      final result = await widget.api.upload(path, {
        'school_code': school.text.trim(),
        ...values,
      }, files);
      final created = Map<String, dynamic>.from(result['data'] as Map);
      if (created['application_ref'] == null ||
          created['access_code'] == null) {
        throw ApiException('The server did not confirm application creation.');
      }
      if (mounted) {
        setState(() {
          confirmation = created;
          reference.text = created['application_ref'];
          files.clear();
          values.clear();
        });
      }
    });
  }

  Future<void> lookup() => run(() async {
    final result = await widget.api.postJson('$path/lookup', {
      'school_code': school.text.trim(),
      'application_ref': reference.text.trim(),
      'access_token': accessCode.text.trim(),
    });
    if (mounted) {
      setState(() {
        status = Map<String, dynamic>.from(result['data'] as Map);
        confirmation = null;
        accessCode.clear();
        files.clear();
      });
    }
  });

  Future<void> corrections() => run(() async {
    if (files.isEmpty) {
      throw ApiException('Choose a requested replacement document.');
    }
    await widget.api.upload('$path/corrections', {
      'school_code': school.text.trim(),
    }, files);
    final result = await widget.api.getJson(
      '$path/status',
      query: {'school_code': school.text.trim()},
    );
    if (mounted) {
      setState(() {
        status = Map<String, dynamic>.from(result['data'] as Map);
        files.clear();
      });
    }
  });

  Widget field(Map<String, dynamic> spec) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: NativeApiField(
      key: ValueKey('${status == null ? 'apply' : 'correct'}:${spec['name']}'),
      spec: spec,
      data: Map<String, dynamic>.from(intake?['data'] as Map? ?? {}),
      enabled: !busy,
      onSave: (value) => values[spec['name']] = value,
      onFile: (name, bytes) => files[spec['name']] = (name: name, bytes: bytes),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final data = intake?['data'] as Map? ?? {};
    final application = status?['application'] as Map? ?? {};
    final documents = status?['documents'] as Map? ?? {};
    final uploadFields = status?['upload_fields'] as Map? ?? {};
    final required = status?['required_documents'] as List? ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Admissions & application status')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text(
                'Apply to your school or use your private application reference and access code to view status.',
              ),
              const SizedBox(height: 20),
              TextField(
                controller: school,
                enabled: !busy && intake == null,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'School code'),
              ),
              const SizedBox(height: 12),
              if (intake == null)
                FilledButton(
                  onPressed: busy ? null : loadSchool,
                  child: const Text('Open admissions'),
                ),
              if (intake != null && status == null && confirmation == null) ...[
                const SizedBox(height: 16),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('New application')),
                    ButtonSegment(value: 1, label: Text('Check status')),
                  ],
                  selected: {tab},
                  onSelectionChanged: busy
                      ? null
                      : (selection) => setState(() {
                          tab = selection.single;
                          error = null;
                        }),
                ),
                const SizedBox(height: 20),
                if (tab == 0 && data['admissions_open'] != true)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text(
                        'Admissions are currently closed. You can still check an existing application.',
                      ),
                    ),
                  ),
                if (tab == 0 && data['admissions_open'] == true) ...[
                  const Text(
                    'Documents may be added later when the school requests corrections. Required school fields are checked before saving.',
                  ),
                  const SizedBox(height: 20),
                  Form(
                    key: form,
                    child: Column(
                      children: [
                        for (final spec
                            in (intake!['fields'] as List)
                                .cast<Map<String, dynamic>>())
                          field(spec),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: busy ? null : apply,
                    icon: const Icon(Icons.send_outlined),
                    label: const Text('Submit application'),
                  ),
                ],
                if (tab == 1) ...[
                  TextField(
                    controller: reference,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      labelText: 'Application reference',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: accessCode,
                    obscureText: true,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      labelText: 'Private access code',
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: busy ? null : lookup,
                    child: const Text('Verify and view status'),
                  ),
                ],
              ],
              if (confirmation != null) ...[
                const SizedBox(height: 20),
                Text(
                  'Application received',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Keep the following private access code. It is shown only on this confirmation and is not saved as a password in the app.',
                ),
                const SizedBox(height: 12),
                SelectableText(
                  'Reference: ${confirmation!['application_ref']}\nPrivate access code: ${confirmation!['access_code']}\nExpires: ${confirmation!['expires_at']}',
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => setState(() {
                    confirmation = null;
                    tab = 1;
                  }),
                  child: const Text('Check application status'),
                ),
              ],
              if (status != null) ...[
                const SizedBox(height: 20),
                Text(
                  '${application['applicant_name']} · ${application['status']}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                Text(
                  'Reference: ${application['application_ref']}\nGrade: ${application['applied_grade']}',
                ),
                for (final entry in uploadFields.entries) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      title: Text(entry.key.toString()),
                      subtitle: Text(
                        '${(documents[entry.key] as Map?)?['status'] ?? 'Not uploaded'}\n${(documents[entry.key] as Map?)?['remarks'] ?? ''}',
                      ),
                    ),
                  ),
                  if ((required.contains(entry.key) &&
                          documents[entry.key] == null) ||
                      [
                        'Rejected',
                        'Replacement Requested',
                      ].contains((documents[entry.key] as Map?)?['status']))
                    field({
                      'name': entry.value,
                      'label': 'Upload ${entry.key}',
                      'type': 'file',
                      'required': false,
                    }),
                ],
                if ([
                  'Incomplete',
                  'Corrections Requested',
                ].contains(application['status']))
                  FilledButton.icon(
                    onPressed: busy ? null : corrections,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Submit requested documents'),
                  ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          await widget.api.postJson('$path/close', {
                            'school_code': school.text.trim(),
                          });
                          if (mounted) {
                            setState(() {
                              status = null;
                              accessCode.clear();
                            });
                          }
                        }),
                  child: const Text('Close private application session'),
                ),
              ],
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
