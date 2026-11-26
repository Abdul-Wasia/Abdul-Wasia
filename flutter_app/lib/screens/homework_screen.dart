import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../app_theme.dart';
import '../data_repository.dart';
import '../local_database.dart';

class HomeworkScreen extends StatefulWidget {
  const HomeworkScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<HomeworkScreen> createState() => _HomeworkScreenState();
}

class _HomeworkScreenState extends State<HomeworkScreen> {
  List<Map<String, Object?>> _homework = [];
  bool _loading = true;
  String? _error;

  bool get _isTeacher => const {
    'Teacher',
    'IT_Admin',
    'Principal',
    'FA',
  }.contains(widget.user.role);
  bool get _isStudent => widget.user.role == 'Student';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.repository.getHomework(widget.user);
      if (!mounted) return;
      setState(() {
        _homework = rows;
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

  Future<void> _createHomework() async {
    final gradeCtrl = TextEditingController();
    final sectionCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final dueCtrl = TextEditingController(
      text: DateTime.now()
          .add(const Duration(days: 7))
          .toIso8601String()
          .substring(0, 10),
    );
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Homework'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description'),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: gradeCtrl,
                decoration: const InputDecoration(labelText: 'Grade'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: sectionCtrl,
                decoration: const InputDecoration(labelText: 'Section'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: subjectCtrl,
                decoration: const InputDecoration(labelText: 'Subject'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dueCtrl,
                decoration: const InputDecoration(
                  labelText: 'Due date (YYYY-MM-DD)',
                ),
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
    if (created != true || !mounted) return;
    try {
      await widget.repository.createHomework(
        widget.user,
        grade: gradeCtrl.text.trim(),
        section: sectionCtrl.text.trim(),
        subject: subjectCtrl.text.trim(),
        title: titleCtrl.text,
        description: descCtrl.text,
        dueDate: dueCtrl.text.trim(),
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Homework created.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _submitHomework(Map<String, Object?> item) async {
    final id = item['id'] as int?;
    if (id == null) return;
    final formKey = GlobalKey<FormState>();
    final contentCtrl = TextEditingController(
      text: item['my_submission_content'] as String? ?? '',
    );
    final existingFileName = item['my_submission_file_name'] as String?;
    Uint8List? bytes;
    String? fileName;
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Submit · ${item['title']}'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: contentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Your answer / notes',
                    ),
                    maxLines: 4,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final files = await FilePicker.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: const [
                          'pdf',
                          'docx',
                          'pptx',
                          'png',
                          'jpg',
                          'jpeg',
                        ],
                      );
                      if (files.isEmpty) return;
                      final file = files.first;
                      final selectedBytes = await file.readAsBytes();
                      setDialogState(() {
                        bytes = selectedBytes;
                        fileName = file.name;
                      });
                    },
                    icon: const Icon(Icons.attach_file_rounded),
                    label: Text(
                      fileName ?? existingFileName ?? 'Attach a file',
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'PDF, DOCX, PPTX, PNG or JPEG · up to 10 MB',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                if (contentCtrl.text.trim().isEmpty &&
                    (bytes == null || bytes!.isEmpty) &&
                    existingFileName == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Enter an answer or attach a file.'),
                    ),
                  );
                  return;
                }
                Navigator.pop(context, {
                  'content': contentCtrl.text,
                  'fileName': fileName,
                  'bytes': bytes,
                });
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    contentCtrl.dispose();
    if (result == null || !mounted) return;
    try {
      await widget.repository.submitHomework(
        widget.user,
        homeworkId: id,
        content: result['content']! as String,
        fileName: result['fileName'] as String?,
        bytes: result['bytes'] as Uint8List?,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Homework submitted.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  Future<void> _reviewSubmissions(Map<String, Object?> item) async {
    try {
      final submissions = await widget.repository.getHomeworkSubmissions(
        widget.user,
        item['id']! as int,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Submissions · ${item['title']}'),
          content: SizedBox(
            width: 420,
            height: 360,
            child: submissions.isEmpty
                ? const Center(child: Text('No submissions yet.'))
                : ListView.separated(
                    itemCount: submissions.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final submission = submissions[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          submission['student_name'] as String? ??
                              submission['student_username'] as String? ??
                              'Student',
                        ),
                        subtitle: Text(
                          '${submission['status']}'
                          '${submission['file_name'] == null ? '' : '\nAttachment: ${submission['file_name']}'}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.pop(context);
                          _showSubmission(submission);
                        },
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load submissions: $e')),
        );
      }
    }
  }

  Future<void> _showSubmission(Map<String, Object?> submission) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          submission['student_name'] as String? ??
              submission['student_username'] as String? ??
              'Homework submission',
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(submission['content'] as String? ?? ''),
              if (submission['file_name'] != null) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () =>
                      _openSubmissionFile(submission['id']! as int),
                  icon: const Icon(Icons.attach_file_rounded),
                  label: Text(submission['file_name']! as String),
                ),
              ],
            ],
          ),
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

  Future<void> _openSubmissionFile(int submissionId) async {
    try {
      final path = await widget.repository.getHomeworkSubmissionPath(
        widget.user,
        submissionId,
      );
      await OpenFilex.open(path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open homework file: $e')),
        );
      }
    }
  }

  Future<void> _deleteHomework(Map<String, Object?> item) async {
    final id = item['id'] as int?;
    if (id == null) return;
    try {
      await widget.repository.deleteHomework(widget.user, id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  String _studentStatus(Map<String, Object?> item) {
    final status = item['my_submission_status'] as String?;
    if (status != null) return status;
    final due = DateTime.tryParse(item['due_date'] as String? ?? '');
    if (due != null && due.isBefore(DateTime.now())) return 'Overdue';
    return 'Pending';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Homework')),
      floatingActionButton: _isTeacher
          ? FloatingActionButton.extended(
              onPressed: _createHomework,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Assign'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _homework.isEmpty
          ? const Center(child: Text('No homework assigned.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _homework.length,
                itemBuilder: (context, index) {
                  final item = _homework[index];
                  final submissions = item['submission_count'] ?? 0;
                  final createdBy = item['created_by'] as int?;
                  final canManage =
                      _isTeacher &&
                      (widget.user.role != 'Teacher' ||
                          createdBy == widget.user.id);
                  final status = _isStudent ? _studentStatus(item) : null;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.edit_note_rounded,
                                color: Colors.orange,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item['title'] as String? ?? 'Untitled',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                              Chip(
                                label: Text('Due ${item['due_date'] ?? '-'}'),
                              ),
                            ],
                          ),
                          if ((item['description'] as String? ?? '')
                              .isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(item['description'] as String),
                          ],
                          const SizedBox(height: 8),
                          Text(
                            '${item['subject']} · Grade ${item['grade']}'
                            '${item['section']} · ${item['teacher_name'] ?? ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: SchoolColors.muted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (_isStudent)
                                Chip(
                                  label: Text(status!),
                                  backgroundColor: status == 'Overdue'
                                      ? Colors.red.shade50
                                      : status == 'Submitted' ||
                                            status == 'Checked'
                                      ? Colors.green.shade50
                                      : null,
                                ),
                              if (_isTeacher)
                                Text(
                                  '$submissions submission(s)',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (_isStudent)
                                FilledButton.tonal(
                                  onPressed: () => _submitHomework(item),
                                  child: Text(
                                    status == 'Submitted' || status == 'Checked'
                                        ? 'Update submission'
                                        : 'Submit',
                                  ),
                                ),
                              if (_isStudent &&
                                  item['my_submission_file_name'] != null)
                                OutlinedButton.icon(
                                  onPressed: () {
                                    final submissionId =
                                        item['my_submission_id'] as int?;
                                    if (submissionId != null) {
                                      _openSubmissionFile(submissionId);
                                    }
                                  },
                                  icon: const Icon(Icons.attach_file_rounded),
                                  label: const Text('Open attachment'),
                                ),
                              if (canManage)
                                OutlinedButton.icon(
                                  onPressed: () => _reviewSubmissions(item),
                                  icon: const Icon(Icons.rate_review_outlined),
                                  label: const Text('Review'),
                                ),
                              if (canManage)
                                IconButton(
                                  tooltip: 'Delete homework',
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                  onPressed: () => _deleteHomework(item),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
