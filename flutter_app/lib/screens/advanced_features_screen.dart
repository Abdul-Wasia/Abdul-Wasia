import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class ConductScreen extends StatefulWidget {
  const ConductScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<ConductScreen> createState() => _ConductScreenState();
}

class _ConductScreenState extends State<ConductScreen> {
  List<Map<String, Object?>> _rows = [];
  bool _loading = true;
  String? _error;

  bool get _canAdd => const {
    'IT_Admin',
    'Principal',
    'FA',
    'Teacher',
  }.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.repository.getConductLogs(widget.user);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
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

  Future<void> _add() async {
    final studentCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final detailsCtrl = TextEditingController();
    var type = 'Commendation';
    var severity = 'Low';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add Conduct Entry'),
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
                  items: const ['Commendation', 'Warning', 'Incident']
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => type = value ?? type),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: severity,
                  decoration: const InputDecoration(labelText: 'Severity'),
                  items: const ['Low', 'Medium', 'High']
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => severity = value ?? severity),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: detailsCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Details'),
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
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final studentId = int.tryParse(studentCtrl.text.trim());
    if (studentId == null) return;
    try {
      await widget.repository.addConductLog(
        widget.user,
        studentUserId: studentId,
        entryType: type,
        title: titleCtrl.text,
        details: detailsCtrl.text,
        severity: severity,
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Conduct & Incidents')),
    floatingActionButton: _canAdd
        ? FloatingActionButton.extended(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Add entry'),
          )
        : null,
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text(_error!))
        : _rows.isEmpty
        ? const Center(child: Text('No conduct records found.'))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _rows.length,
            itemBuilder: (context, index) {
              final row = _rows[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.psychology_rounded),
                  title: Text(row['title'] as String? ?? ''),
                  subtitle: Text(
                    '${row['entry_type']} · ${row['student_name']} · ${row['severity']}\n${row['details'] ?? ''}',
                  ),
                  isThreeLine: true,
                ),
              );
            },
          ),
  );
}

class AIAssistantScreen extends StatefulWidget {
  const AIAssistantScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<AIAssistantScreen> createState() => _AIAssistantScreenState();
}

class _AIAssistantScreenState extends State<AIAssistantScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _chatCtrl = TextEditingController();
  final _sourceCtrl = TextEditingController();
  final _chat = <Map<String, String>>[];
  final _quiz = <Map<String, String>>[];
  final _plan = <String>[];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _chatCtrl.dispose();
    _sourceCtrl.dispose();
    super.dispose();
  }

  String _offlineAnswer(String question) {
    final lower = question.toLowerCase();
    if (lower.contains('attendance')) {
      return 'For attendance, open the Attendance module, choose Grade and Section, select the date, and mark each student Present, Absent, Late or Leave.';
    }
    if (lower.contains('fee') || lower.contains('payment')) {
      return 'Use the Fees module to view charges and balances. Finance users can add fee charges and record payments.';
    }
    if (lower.contains('exam') || lower.contains('result')) {
      return 'Use Exam Schedule for exam dates and Results & Grades for entering or reviewing marks.';
    }
    if (lower.contains('leave')) {
      return 'Submit leave from the Leave module. Principals, Finance or Faculty Advisors can review requests according to their role.';
    }
    if (lower.contains('library') || lower.contains('book')) {
      return 'Open Library to browse books. Authorized staff can add books and manage issue/return records.';
    }
    if (lower.contains('admission')) {
      return 'Open Admissions to submit, review, request corrections or enroll applications. Use the application reference for public status lookup.';
    }
    return 'I am the offline Demo study assistant. Ask about attendance, fees, results, leave, library, timetable or admissions.';
  }

  void _sendChat() {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _chat.add({'role': 'You', 'text': text});
      _chat.add({'role': 'Assistant', 'text': _offlineAnswer(text)});
      _chatCtrl.clear();
    });
  }

  void _generateQuiz() {
    final source = _sourceCtrl.text.trim();
    setState(() {
      _quiz
        ..clear()
        ..addAll([
          {
            'question':
                'What is the main topic discussed in the study material?',
            'answer': source.isEmpty
                ? 'Review the provided course material.'
                : source,
          },
          {
            'question': 'Which key term is most important in this lesson?',
            'answer': 'Write down and explain the primary term introduced by the teacher.',
          },
          {
            'question': 'Give one example that supports the lesson.',
            'answer': 'Use a real classroom or textbook example.',
          },
        ]);
    });
  }

  void _generatePlan() {
    setState(() {
      _plan
        ..clear()
        ..addAll([
          'Day 1: Read the chapter summary and underline key terms.',
          'Day 2: Complete one revision exercise for each section.',
          'Day 3: Practice 10 short questions and 3 long questions.',
          'Day 4: Review mistakes and revise difficult topics.',
          'Day 5: Attempt a timed self-test.',
          'Day 6: Rest and briefly review formulae or definitions.',
          'Day 7: Discuss difficult questions with the teacher.',
        ]);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('AI Study Assistant'),
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabs: const [
          Tab(text: 'Chat'),
          Tab(text: 'Summarizer'),
          Tab(text: 'Quiz'),
          Tab(text: 'Study Plan'),
        ],
      ),
    ),
    body: TabBarView(
      controller: _tabs,
      children: [
        Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _chat.length,
                itemBuilder: (context, index) {
                  final message = _chat[index];
                  final isUser = message['role'] == 'You';
                  return Align(
                    alignment: isUser
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 560),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isUser
                            ? const Color(0xFF2563EB)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        message['text'] ?? '',
                        style: TextStyle(
                          color: isUser
                              ? Colors.white
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _chatCtrl,
                      onSubmitted: (_) => _sendChat(),
                      decoration: const InputDecoration(
                        hintText: 'Ask a SchoolSync question...',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sendChat,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _sourceCtrl,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Paste course material',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () {
                  final source = _sourceCtrl.text.trim();
                  if (source.isEmpty) return;
                  showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Offline Summary'),
                      content: Text(
                        source.length <= 500
                            ? source
                            : '${source.substring(0, 500)}…',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  );
                },
                icon: const Icon(Icons.summarize_rounded),
                label: const Text('Summarize'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _sourceCtrl,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Study topic or course material',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _generateQuiz,
                icon: const Icon(Icons.quiz_rounded),
                label: const Text('Generate Demo Quiz'),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _quiz.isEmpty
                    ? const Center(child: Text('No quiz generated yet.'))
                    : ListView.builder(
                        itemCount: _quiz.length,
                        itemBuilder: (context, index) => Card(
                          child: ListTile(
                            leading: CircleAvatar(child: Text('${index + 1}')),
                            title: Text(_quiz[index]['question'] ?? ''),
                            subtitle: Text(
                              'Suggested answer: ${_quiz[index]['answer']}',
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              FilledButton.icon(
                onPressed: _generatePlan,
                icon: const Icon(Icons.calendar_month_rounded),
                label: const Text('Generate 7-Day Study Plan'),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _plan.isEmpty
                    ? const Center(child: Text('No study plan generated yet.'))
                    : ListView.builder(
                        itemCount: _plan.length,
                        itemBuilder: (context, index) => Card(
                          child: ListTile(
                            leading: const Icon(Icons.check_circle_outline),
                            title: Text(_plan[index]),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class SchoolReportsScreen extends StatefulWidget {
  const SchoolReportsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<SchoolReportsScreen> createState() => _SchoolReportsScreenState();
}

class _SchoolReportsScreenState extends State<SchoolReportsScreen> {
  Map<String, int>? _stats;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final stats = await widget.repository.getDashboardStats(widget.user);
    if (!mounted) return;
    setState(() => _stats = stats);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('School Reports')),
    body: _stats == null
        ? const Center(child: CircularProgressIndicator())
        : GridView.count(
            crossAxisCount: 2,
            padding: const EdgeInsets.all(16),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            children: _stats!.entries
                .map(
                  (entry) => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${entry.value}',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(entry.key, textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
  );
}

class FeeDefaultersScreen extends StatefulWidget {
  const FeeDefaultersScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<FeeDefaultersScreen> createState() => _FeeDefaultersScreenState();
}

class _FeeDefaultersScreenState extends State<FeeDefaultersScreen> {
  List<Map<String, Object?>> _fees = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final fees = await widget.repository.getFees(widget.user);
    if (!mounted) return;
    setState(() {
      _fees = fees.where((fee) {
        final status = fee['status'] as String? ?? '';
        final amount = (fee['amount_minor'] as num?)?.toInt() ?? 0;
        final paid = (fee['paid_minor'] as num?)?.toInt() ?? 0;
        return status == 'Overdue' || paid < amount;
      }).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fee Defaulters')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _fees.isEmpty
        ? const Center(child: Text('No outstanding fee records.'))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _fees.length,
            itemBuilder: (context, index) {
              final fee = _fees[index];
              final amount = (fee['amount_minor'] as num?)?.toInt() ?? 0;
              final paid = (fee['paid_minor'] as num?)?.toInt() ?? 0;
              return Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.red,
                  ),
                  title: Text(fee['student_name'] as String? ?? ''),
                  subtitle: Text('${fee['title']} · Due ${fee['due_date']}'),
                  trailing: Text(
                    ((amount - paid) / 100).toStringAsFixed(2),
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              );
            },
          ),
  );
}

class MedicalProfileScreen extends StatefulWidget {
  const MedicalProfileScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<MedicalProfileScreen> createState() => _MedicalProfileScreenState();
}

class _MedicalProfileScreenState extends State<MedicalProfileScreen> {
  List<Map<String, Object?>> _records = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final records = await widget.repository.getRecords(widget.user, 'Medical');
    if (!mounted) return;
    setState(() => _records = records);
  }

  Future<void> _save() async {
    final emergencyCtrl = TextEditingController();
    final medicalCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Medical & Emergency Profile'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emergencyCtrl,
              decoration: const InputDecoration(labelText: 'Emergency contact'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: medicalCtrl,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Medical conditions, allergies and medication',
              ),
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
    if (saved != true || !mounted) return;
    await widget.repository.createRecord(
      widget.user,
      type: 'Medical',
      title: 'My medical and emergency profile',
      details:
          'Emergency contact: ${emergencyCtrl.text}\nMedical details: ${medicalCtrl.text}',
      status: 'Saved',
      ownerUsername: widget.user.username,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Medical & Emergency Profile')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _save,
      icon: const Icon(Icons.add),
      label: const Text('Update profile'),
    ),
    body: _records.isEmpty
        ? const Center(
            child: Text('No medical or emergency profile has been saved.'),
          )
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _records.length,
            itemBuilder: (context, index) => Card(
              child: ListTile(
                leading: const Icon(
                  Icons.medical_services_rounded,
                  color: Colors.red,
                ),
                title: Text(_records[index]['title'] as String? ?? ''),
                subtitle: Text(_records[index]['details'] as String? ?? ''),
              ),
            ),
          ),
  );
}

class BoardResultsScreen extends StatefulWidget {
  const BoardResultsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<BoardResultsScreen> createState() => _BoardResultsScreenState();
}

class _BoardResultsScreenState extends State<BoardResultsScreen> {
  List<Map<String, Object?>> _rows = [];
  bool _loading = true;
  String? _error;

  bool get _canManage =>
      const {'IT_Admin', 'Principal', 'FA'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.repository.getBoardBatches(widget.user);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _error = null;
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

  Future<void> _create() async {
    final nameCtrl = TextEditingController();
    final gradeCtrl = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Board Batch'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Batch name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: gradeCtrl,
              decoration: const InputDecoration(labelText: 'Grade (optional)'),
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
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (created != true || !mounted) return;
    try {
      await widget.repository.createBoardBatch(
        widget.user,
        batchName: nameCtrl.text,
        grade: gradeCtrl.text,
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Board Results')),
    floatingActionButton: _canManage
        ? FloatingActionButton.extended(
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: const Text('New batch'),
          )
        : null,
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text(_error!))
        : _rows.isEmpty
        ? const Center(child: Text('No board result batches found.'))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _rows.length,
            itemBuilder: (context, index) {
              final row = _rows[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.fact_check_rounded),
                  title: Text(row['batch_name'] as String? ?? ''),
                  subtitle: Text(
                    '${row['exam_type']} · Grade ${row['grade']} · ${row['published'] == 1 ? 'Published' : 'Draft'}',
                  ),
                  trailing: Text('${row['entry_count']} entries'),
                ),
              );
            },
          ),
  );
}

class ParentCommunicationScreen extends StatefulWidget {
  const ParentCommunicationScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<ParentCommunicationScreen> createState() =>
      _ParentCommunicationScreenState();
}

class _ParentCommunicationScreenState extends State<ParentCommunicationScreen> {
  List<Map<String, Object?>> _rows = [];
  bool _loading = true;

  bool get _canAdd => widget.user.canContactGuardians;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.repository.getParentLogs(widget.user);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    late final List<Map<String, Object?>> students;
    try {
      students = await widget.repository.getStudentAccounts(widget.user);
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load students: $error')));
      return;
    }
    if (!mounted) return;
    if (students.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No active students in this school.')));
      return;
    }
    int? studentId;
    var message = '';
    var channel = 'WhatsApp';
    var template = 'Fee Reminder';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Record Parent Contact'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Student'),
                  items: [for (final student in students) DropdownMenuItem(
                    value: student['id'] as int,
                    child: Text('${student['full_name']} · ${student['grade']}-${student['section']} · ${student['roll_number']}'),
                  )],
                  onChanged: (value) => setDialogState(() => studentId = value),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: channel,
                  decoration: const InputDecoration(labelText: 'Channel'),
                  items: const ['WhatsApp', 'SMS', 'Call']
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => channel = value ?? channel),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: template,
                  decoration: const InputDecoration(labelText: 'Template'),
                  items:
                      const [
                            'Fee Reminder',
                            'Absenteeism',
                            'Commendation',
                            'Warning',
                            'General',
                          ]
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                  onChanged: (value) =>
                      setDialogState(() => template = value ?? template),
                ),
                const SizedBox(height: 12),
                TextField(
                  onChanged: (value) => setDialogState(() => message = value),
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Message'),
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
              onPressed: studentId == null || message.trim().isEmpty ? null : () => Navigator.pop(context, true),
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.logParentMessage(
        widget.user,
        studentUserId: studentId!,
        channel: channel,
        templateType: template,
        message: message,
      );
      if (mounted) await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Parent Communication')),
    floatingActionButton: _canAdd
        ? FloatingActionButton.extended(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Record contact'),
          )
        : null,
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _rows.isEmpty
        ? const Center(child: Text('No guardian communication records.'))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _rows.length,
            itemBuilder: (context, index) {
              final row = _rows[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.chat_rounded),
                  title: Text(row['student_name'] as String? ?? ''),
                  subtitle: Text(
                    '${row['channel']} · ${row['template_type']}\n${row['message']}',
                  ),
                  isThreeLine: true,
                ),
              );
            },
          ),
  );
}

class DocumentVerificationScreen extends StatefulWidget {
  const DocumentVerificationScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<DocumentVerificationScreen> createState() =>
      _DocumentVerificationScreenState();
}

class _DocumentVerificationScreenState
    extends State<DocumentVerificationScreen> {
  List<Map<String, Object?>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await widget.repository.getDocumentVerifications(widget.user);
    if (!mounted) return;
    setState(() => _rows = rows);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Document Verification')),
    body: _rows.isEmpty
        ? const Center(child: Text('No document verification records.'))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _rows.length,
            itemBuilder: (context, index) {
              final row = _rows[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.verified_user_rounded),
                  title: Text(row['document_type'] as String? ?? ''),
                  subtitle: Text('${row['student_name']} · ${row['status']}'),
                  trailing: Text(row['status'] as String? ?? ''),
                ),
              );
            },
          ),
  );
}

class ActivityLogScreen extends StatefulWidget {
  const ActivityLogScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<ActivityLogScreen> createState() => _ActivityLogScreenState();
}

class _ActivityLogScreenState extends State<ActivityLogScreen> {
  List<Map<String, Object?>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.repository.getActivityLog(widget.user);
      if (!mounted) return;
      setState(() => _rows = rows);
    } catch (e) {
      if (!mounted) return;
      setState(() => _rows = []);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Activity Log')),
    body: _rows.isEmpty
        ? const Center(child: Text('No activity has been recorded.'))
        : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _rows.length,
            itemBuilder: (context, index) {
              final row = _rows[index];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: Text(row['action'] as String? ?? ''),
                  subtitle: Text(
                    '${row['details']} · ${row['user_name'] ?? 'System'}',
                  ),
                ),
              );
            },
          ),
  );
}

class AcademicAnalyticsScreen extends StatefulWidget {
  const AcademicAnalyticsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<AcademicAnalyticsScreen> createState() =>
      _AcademicAnalyticsScreenState();
}

class _AcademicAnalyticsScreenState extends State<AcademicAnalyticsScreen> {
  final _gradeCtrl = TextEditingController(text: '6');
  final _sectionCtrl = TextEditingController(text: 'A');
  List<Map<String, Object?>> _rows = [];
  bool _loading = false;

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.repository.getClassAnalytics(
        widget.user,
        grade: _gradeCtrl.text.trim(),
        section: _sectionCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Academic Analytics')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _gradeCtrl,
                  decoration: const InputDecoration(labelText: 'Grade'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _sectionCtrl,
                  decoration: const InputDecoration(labelText: 'Section'),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(onPressed: _load, child: const Text('Load')),
            ],
          ),
        ),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: _rows.isEmpty
                ? const Center(
                    child: Text(
                      'Load a class to view subject averages and pass rates.',
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _rows.length,
                    itemBuilder: (context, index) {
                      final row = _rows[index];
                      final possible =
                          (row['total_possible'] as num?)?.toInt() ?? 0;
                      final marks = (row['total_marks'] as num?)?.toInt() ?? 0;
                      final average = possible == 0
                          ? 0
                          : ((marks / possible) * 100);
                      final pass = (row['pass_count'] as num?)?.toInt() ?? 0;
                      final students =
                          (row['student_count'] as num?)?.toInt() ?? 0;
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.analytics_rounded),
                          title: Text(row['subject'] as String? ?? ''),
                          subtitle: Text(
                            'Average ${average.toStringAsFixed(1)}% · $pass/$students passed',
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

class AttendanceRegisterScreen extends StatefulWidget {
  const AttendanceRegisterScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<AttendanceRegisterScreen> createState() =>
      _AttendanceRegisterScreenState();
}

class _AttendanceRegisterScreenState extends State<AttendanceRegisterScreen> {
  final _gradeCtrl = TextEditingController(text: '6');
  final _sectionCtrl = TextEditingController(text: 'A');
  final _dateCtrl = TextEditingController(text: '2026-11-26');
  List<Map<String, Object?>> _rows = [];
  bool _loading = false;

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.repository.getClassAttendance(
        widget.user,
        grade: _gradeCtrl.text.trim(),
        section: _sectionCtrl.text.trim(),
        date: _dateCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Failed: $e')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Attendance Register')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _gradeCtrl,
                      decoration: const InputDecoration(labelText: 'Grade'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _sectionCtrl,
                      decoration: const InputDecoration(labelText: 'Section'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _dateCtrl,
                      decoration: const InputDecoration(labelText: 'Date'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(onPressed: _load, child: const Text('Load')),
                ],
              ),
            ],
          ),
        ),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: _rows.isEmpty
                ? const Center(
                    child: Text('No attendance entries for this class/date.'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: _rows.length,
                    itemBuilder: (context, index) {
                      final row = _rows[index];
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.person_rounded),
                          title: Text(
                            row['full_name'] as String? ??
                                row['username'] as String? ??
                                '',
                          ),
                          subtitle: Text(
                            'Roll ${row['roll_number']} · ${row['status'] ?? 'Not marked'}',
                          ),
                          trailing: Text(row['status'] as String? ?? '-'),
                        ),
                      );
                    },
                  ),
          ),
      ],
    ),
  );
}
