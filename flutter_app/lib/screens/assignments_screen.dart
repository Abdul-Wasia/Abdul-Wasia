import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../data_repository.dart';
import '../local_database.dart';

class AssignmentsScreen extends StatefulWidget {
  const AssignmentsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<AssignmentsScreen> createState() => _AssignmentsScreenState();
}

class _AssignmentsScreenState extends State<AssignmentsScreen> {
  static const _staffRoles = {'Teacher', 'IT_Admin', 'Principal', 'FA'};
  static const _allowedExtensions = [
    'pdf',
    'docx',
    'pptx',
    'png',
    'jpg',
    'jpeg',
  ];

  List<Map<String, Object?>> _assignments = [];
  bool _loading = true;
  String? _error;

  bool get _isStudent => widget.user.role == 'Student';
  bool get _canManage => _staffRoles.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final assignments = await widget.repository.getAssignments(widget.user);
      if (!mounted) return;
      setState(() {
        _assignments = assignments;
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

  Future<void> _createAssignment() async {
    final formKey = GlobalKey<FormState>();
    final gradeController = TextEditingController();
    final sectionController = TextEditingController();
    final subjectController = TextEditingController();
    final titleController = TextEditingController();
    final descriptionController = TextEditingController();
    final marksController = TextEditingController(text: '100');
    DateTime dueDate = DateTime.now().add(const Duration(days: 7));

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create assignment'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: titleController,
                    decoration: const InputDecoration(labelText: 'Title'),
                    validator: _required,
                  ),
                  TextFormField(
                    controller: gradeController,
                    decoration: const InputDecoration(labelText: 'Grade'),
                    validator: _required,
                  ),
                  TextFormField(
                    controller: sectionController,
                    decoration: const InputDecoration(labelText: 'Section'),
                    validator: _required,
                  ),
                  TextFormField(
                    controller: subjectController,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    validator: _required,
                  ),
                  TextFormField(
                    controller: descriptionController,
                    decoration: const InputDecoration(
                      labelText: 'Instructions',
                    ),
                    maxLines: 3,
                  ),
                  TextFormField(
                    controller: marksController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Total marks'),
                    validator: (value) {
                      final marks = int.tryParse(value?.trim() ?? '');
                      if (marks == null || marks < 1 || marks > 1000) {
                        return 'Enter a number from 1 to 1000.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final selected = await showDatePicker(
                        context: context,
                        initialDate: dueDate,
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(
                          const Duration(days: 3650),
                        ),
                      );
                      if (selected != null) {
                        setDialogState(() => dueDate = selected);
                      }
                    },
                    icon: const Icon(Icons.event_outlined),
                    label: Text('Due ${_dateLabel(dueDate)}'),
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
                Navigator.pop(context, {
                  'grade': gradeController.text.trim(),
                  'section': sectionController.text.trim(),
                  'subject': subjectController.text.trim(),
                  'title': titleController.text.trim(),
                  'description': descriptionController.text.trim(),
                  'dueDate': _dateValue(dueDate),
                  'totalMarks': marksController.text.trim(),
                });
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    gradeController.dispose();
    sectionController.dispose();
    subjectController.dispose();
    titleController.dispose();
    descriptionController.dispose();
    marksController.dispose();

    if (values == null || !mounted) return;
    try {
      await widget.repository.createAssignment(
        widget.user,
        grade: values['grade']!,
        section: values['section']!,
        subject: values['subject']!,
        title: values['title']!,
        description: values['description']!,
        dueDate: values['dueDate']!,
        totalMarks: int.parse(values['totalMarks']!),
      );
      await _load();
      _showMessage('Assignment created.');
    } catch (e) {
      _showMessage('Could not create assignment: $e');
    }
  }

  Future<void> _submitAssignment(Map<String, Object?> assignment) async {
    if (assignment['my_submission_status'] == 'Graded') {
      _showMessage('This assignment has already been graded.');
      return;
    }
    final formKey = GlobalKey<FormState>();
    final contentController = TextEditingController(
      text: assignment['my_submission_content'] as String? ?? '',
    );
    Uint8List? bytes;
    String? selectedFileName;
    final existingFileName = assignment['my_submission_file_name'] as String?;

    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Submit · ${assignment['title']}'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: contentController,
                    decoration: const InputDecoration(
                      labelText: 'Response / notes',
                      alignLabelWithHint: true,
                    ),
                    minLines: 3,
                    maxLines: 6,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final files = await FilePicker.pickFiles(
                        type: FileType.custom,
                        allowedExtensions: _allowedExtensions,
                      );
                      if (files.isEmpty) return;
                      final file = files.first;
                      final fileBytes = await file.readAsBytes();
                      setDialogState(() {
                        bytes = fileBytes;
                        selectedFileName = file.name;
                      });
                    },
                    icon: const Icon(Icons.attach_file_rounded),
                    label: Text(
                      selectedFileName ??
                          existingFileName ??
                          'Attach a file (optional)',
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
                if (contentController.text.trim().isEmpty &&
                    (bytes == null || bytes!.isEmpty)) {
                  _showMessage('Enter a response or attach a new file.');
                  return;
                }
                Navigator.pop(context, {
                  'content': contentController.text,
                  'fileName': selectedFileName,
                  'bytes': bytes,
                });
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    contentController.dispose();
    if (result == null || !mounted) return;
    try {
      await widget.repository.submitAssignment(
        widget.user,
        assignmentId: assignment['id']! as int,
        content: result['content']! as String,
        fileName: result['fileName'] as String?,
        bytes: result['bytes'] as Uint8List?,
      );
      await _load();
      _showMessage('Assignment submitted.');
    } catch (e) {
      _showMessage('Could not submit assignment: $e');
    }
  }

  Future<void> _reviewSubmissions(Map<String, Object?> assignment) async {
    try {
      final submissions = await widget.repository.getSubmissions(
        widget.user,
        assignment['id']! as int,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Submissions · ${assignment['title']}'),
          content: SizedBox(
            width: 420,
            height: 380,
            child: submissions.isEmpty
                ? const Center(child: Text('No submissions yet.'))
                : ListView.separated(
                    itemCount: submissions.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final submission = submissions[index];
                      final marks = submission['marks_hundredths'] as int?;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          submission['student_name'] as String? ??
                              submission['student_username'] as String? ??
                              'Student',
                        ),
                        subtitle: Text(
                          '${submission['status']}'
                          '${marks == null ? '' : ' · ${(marks / 100).toStringAsFixed(2)} / ${assignment['total_marks']}'}'
                          '${submission['file_name'] == null ? '' : '\nAttachment: ${submission['file_name']}'}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          Navigator.pop(context);
                          _showSubmission(assignment, submission);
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
      _showMessage('Could not load submissions: $e');
    }
  }

  Future<void> _showSubmission(
    Map<String, Object?> assignment,
    Map<String, Object?> submission,
  ) async {
    final marks = submission['marks_hundredths'] as int?;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          submission['student_name'] as String? ??
              submission['student_username'] as String? ??
              'Student submission',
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
              if (marks != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Grade: ${(marks / 100).toStringAsFixed(2)} / '
                  '${assignment['total_marks']}',
                ),
              ],
              if ((submission['feedback'] as String? ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Feedback: ${submission['feedback']}'),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (_canManage)
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                _gradeSubmission(assignment, submission);
              },
              child: Text(marks == null ? 'Grade' : 'Update grade'),
            ),
        ],
      ),
    );
  }

  Future<void> _gradeSubmission(
    Map<String, Object?> assignment,
    Map<String, Object?> submission,
  ) async {
    final formKey = GlobalKey<FormState>();
    final existingMarks = submission['marks_hundredths'] as int?;
    final marksController = TextEditingController(
      text: existingMarks == null
          ? ''
          : (existingMarks / 100).toStringAsFixed(2),
    );
    final feedbackController = TextEditingController(
      text: submission['feedback'] as String? ?? '',
    );
    final grade = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Grade submission'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: marksController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Marks (out of ${assignment['total_marks']})',
                ),
                validator: (value) {
                  final marks = double.tryParse(value?.trim() ?? '');
                  final total = assignment['total_marks']! as int;
                  if (marks == null ||
                      !marks.isFinite ||
                      marks < 0 ||
                      marks > total) {
                    return 'Enter marks from 0 to $total.';
                  }
                  return null;
                },
              ),
              TextFormField(
                controller: feedbackController,
                decoration: const InputDecoration(labelText: 'Feedback'),
                maxLines: 3,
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
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(context, {
                'marks': marksController.text.trim(),
                'feedback': feedbackController.text.trim(),
              });
            },
            child: const Text('Save grade'),
          ),
        ],
      ),
    );
    marksController.dispose();
    feedbackController.dispose();
    if (grade == null || !mounted) return;
    try {
      final marks = double.parse(grade['marks']!);
      await widget.repository.gradeSubmission(
        widget.user,
        submissionId: submission['id']! as int,
        marksHundredths: (marks * 100).round(),
        feedback: grade['feedback']!,
      );
      await _load();
      _showMessage('Grade saved.');
    } catch (e) {
      _showMessage('Could not save grade: $e');
    }
  }

  Future<void> _deleteAssignment(Map<String, Object?> assignment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete assignment?'),
        content: Text('Delete "${assignment['title']}" and its submissions?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.deleteAssignment(
        widget.user,
        assignment['id']! as int,
      );
      await _load();
      _showMessage('Assignment deleted.');
    } catch (e) {
      _showMessage('Could not delete assignment: $e');
    }
  }

  Future<void> _openSubmissionFile(int submissionId) async {
    try {
      final path = await widget.repository.getAssignmentSubmissionPath(
        widget.user,
        submissionId,
      );
      await OpenFilex.open(path);
    } catch (e) {
      _showMessage('Could not open submission: $e');
    }
  }

  Future<void> _openStudentSubmissionFile(int assignmentId) async {
    try {
      final submissions = await widget.repository.getSubmissions(
        widget.user,
        assignmentId,
      );
      if (submissions.isEmpty || submissions.first['file_name'] == null) {
        _showMessage('There is no attachment for this submission.');
        return;
      }
      final path = await widget.repository.getAssignmentSubmissionPath(
        widget.user,
        submissions.first['id']! as int,
      );
      await OpenFilex.open(path);
    } catch (e) {
      _showMessage('Could not open submission: $e');
    }
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;

  String _dateLabel(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  String _dateValue(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assignments'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _createAssignment,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Create assignment'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Could not load assignments: $_error'),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() => _loading = true);
                        _load();
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            )
          : _assignments.isEmpty
          ? RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                children: const [
                  SizedBox(height: 180),
                  Center(child: Text('No assignments yet.')),
                ],
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                itemCount: _assignments.length,
                itemBuilder: (context, index) {
                  final assignment = _assignments[index];
                  final status = assignment['my_submission_status'] as String?;
                  final createdBy = assignment['created_by'] as int?;
                  final canReview =
                      _canManage &&
                      (widget.user.role != 'Teacher' ||
                          createdBy == widget.user.id);
                  final canDelete =
                      _canManage &&
                      (widget.user.role != 'Teacher' ||
                          createdBy == widget.user.id);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.assignment_rounded),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  assignment['title']! as String,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Chip(
                                label: Text('Due ${assignment['due_date']}'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Grade ${assignment['grade']}-${assignment['section']}'
                            ' · ${assignment['subject']}'
                            ' · ${assignment['total_marks']} marks',
                          ),
                          if ((assignment['description'] as String? ?? '')
                              .isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(assignment['description']! as String),
                          ],
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (_isStudent) ...[
                                if (status == 'Graded')
                                  Chip(
                                    avatar: const Icon(
                                      Icons.check_circle_outline,
                                      size: 18,
                                    ),
                                    label: Text(
                                      'Graded · ${((assignment['my_marks_hundredths'] as int? ?? 0) / 100).toStringAsFixed(2)} / ${assignment['total_marks']}',
                                    ),
                                  )
                                else if (status == 'Submitted')
                                  const Chip(label: Text('Submitted')),
                                FilledButton.tonal(
                                  onPressed: status == 'Graded'
                                      ? null
                                      : () => _submitAssignment(assignment),
                                  child: Text(
                                    status == null ? 'Submit' : 'Update',
                                  ),
                                ),
                                if (status == 'Graded' &&
                                    (assignment['my_feedback'] as String? ?? '')
                                        .isNotEmpty)
                                  Text(
                                    'Feedback: ${assignment['my_feedback']}',
                                  ),
                                if (assignment['my_submission_file_name'] !=
                                    null)
                                  OutlinedButton.icon(
                                    onPressed: () => _openStudentSubmissionFile(
                                      assignment['id']! as int,
                                    ),
                                    icon: const Icon(Icons.attach_file_rounded),
                                    label: const Text('Open attachment'),
                                  ),
                              ],
                              if (canReview)
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _reviewSubmissions(assignment),
                                  icon: const Icon(Icons.rate_review_outlined),
                                  label: Text(
                                    'Review ${assignment['submission_count']}',
                                  ),
                                ),
                              if (canDelete)
                                IconButton(
                                  tooltip: 'Delete assignment',
                                  onPressed: () =>
                                      _deleteAssignment(assignment),
                                  icon: const Icon(Icons.delete_outline),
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
