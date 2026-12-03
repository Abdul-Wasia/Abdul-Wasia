import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_service.dart';
import '../app_theme.dart';
import '../live_app.dart';
import 'document_preview_screen.dart';

String label(String value) => value
    .replaceAll('_', ' ')
    .split(' ')
    .map((s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}')
    .join(' ');

class LiveWorkspace extends StatefulWidget {
  const LiveWorkspace({super.key, required this.session});
  final LiveSession session;
  @override
  State<LiveWorkspace> createState() => _LiveWorkspaceState();
}

class _LiveWorkspaceState extends State<LiveWorkspace> {
  late Future<Map<String, dynamic>> catalog;
  int tab = 0;
  @override
  void initState() {
    super.initState();
    catalog = widget.session.repository.catalog();
  }

  void refresh() =>
      setState(() => catalog = widget.session.repository.catalog());

  Future<void> open(
    String id,
    String title, [
    Map<String, String> args = const {},
  ]) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LiveModuleScreen(
          session: widget.session,
          id: id,
          title: title,
          args: args,
        ),
      ),
    );
    if (mounted) refresh();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user!;
    return Scaffold(
      appBar: AppBar(
        title: const Text('SchoolSync'),
        actions: [
          IconButton(
            tooltip: 'Refresh live data',
            onPressed: refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(icon: Icon(Icons.grid_view), label: 'Modules'),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
      body: tab == 2
          ? _Profile(session: widget.session)
          : FutureBuilder<Map<String, dynamic>>(
              future: catalog,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return LiveError(error: snapshot.error!, retry: refresh);
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final modules = (snapshot.data!['modules'] as List)
                    .cast<Map<String, dynamic>>();
                final dashboard = modules
                    .where((m) => (m['id'] as String).endsWith('-dashboard'))
                    .firstOrNull;
                return RefreshIndicator(
                  onRefresh: () async {
                    refresh();
                    await catalog;
                  },
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (tab == 0) ...[
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            gradient: const LinearGradient(
                              colors: [SchoolColors.navy, SchoolColors.primary],
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.school,
                                size: 36,
                                color: Colors.white,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Welcome, ${user.username}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${user.schoolName}\n${label(user.userType)} · Live workspace',
                                style: const TextStyle(color: Colors.white),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (dashboard != null)
                          FilledButton.icon(
                            onPressed: () => open(dashboard['id'], 'Dashboard'),
                            icon: const Icon(Icons.insights),
                            label: const Text('View live dashboard'),
                          ),
                        const SizedBox(height: 16),
                      ],
                      if (modules.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'No modules are assigned to this workspace. Contact your school administrator.',
                            ),
                          ),
                        ),
                      LayoutBuilder(
                        builder: (context, constraints) => GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: constraints.maxWidth > 720
                              ? 3
                              : constraints.maxWidth > 400
                              ? 2
                              : 1,
                          childAspectRatio: constraints.maxWidth > 400
                              ? 1.65
                              : 3.4,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          children: modules
                              .where(
                                (m) =>
                                    !(m['id'] as String).endsWith('-dashboard'),
                              )
                              .map(
                                (m) => Card(
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => open(m['id'], m['title']),
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            _moduleIcon(m['id']),
                                            color: SchoolColors.primary,
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            m['title'],
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      if ([
                        'IT_Admin',
                        'Principal',
                        'FA',
                        'Teacher',
                        'Student',
                      ].contains(user.userType))
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: FilledButton.tonalIcon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    AiAssistantScreen(api: widget.session.api),
                              ),
                            ),
                            icon: const Icon(Icons.auto_awesome),
                            label: const Text('Academic AI assistant'),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

IconData _moduleIcon(String id) {
  if (id.contains('fee') || id.contains('payroll') || id.contains('salary')) {
    return Icons.account_balance_wallet_outlined;
  }
  if (id.contains('attendance')) return Icons.fact_check_outlined;
  if (id.contains('leave') ||
      id.contains('calendar') ||
      id.contains('timetable')) {
    return Icons.calendar_month;
  }
  if (id.contains('library') || id.contains('books')) {
    return Icons.local_library_outlined;
  }
  if (id.contains('document') || id.contains('record')) {
    return Icons.folder_open;
  }
  if (id.contains('notice')) return Icons.campaign_outlined;
  if (id.contains('account') ||
      id.contains('student') ||
      id.contains('school')) {
    return Icons.groups_outlined;
  }
  return Icons.school_outlined;
}

class LiveModuleScreen extends StatefulWidget {
  const LiveModuleScreen({
    super.key,
    required this.session,
    required this.id,
    required this.title,
    this.args = const {},
  });
  final LiveSession session;
  final String id;
  final String title;
  final Map<String, String> args;
  @override
  State<LiveModuleScreen> createState() => _LiveModuleScreenState();
}

class _LiveModuleScreenState extends State<LiveModuleScreen> {
  late Map<String, String> query;
  late Future<Map<String, dynamic>> data;
  @override
  void initState() {
    super.initState();
    query = {...widget.args};
    data = load();
  }

  Future<Map<String, dynamic>> load() =>
      widget.session.repository.module(widget.id, query);
  void refresh() => setState(() => data = load());
  Future<void> action(
    Map<String, dynamic> action,
    Map<String, dynamic> payload,
  ) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => LiveFormScreen(
          session: widget.session,
          module: widget.id,
          action: action,
          args: query,
          data: payload['data'] as Map<String, dynamic>? ?? {},
        ),
      ),
    );
    if (mounted && result == true) {
      await widget.session.refreshIdentity();
      if (mounted) refresh();
    }
  }

  Future<void> filter(Map<String, dynamic> payload) async {
    final specs = (payload['filters'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => _FilterScreen(fields: specs, values: query),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      query = {
        ...widget.args,
        ...result.map((k, v) => MapEntry(k, v.toString())),
      };
      data = load();
    });
  }

  Future<void> detail(String id, String title, Map<String, String> args) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => LiveModuleScreen(
          session: widget.session,
          id: id,
          title: title,
          args: args,
        ),
      ),
    );
    if (mounted) refresh();
  }

  Future<void> download(
    String kind,
    Map<String, String> args,
    String name,
  ) async {
    try {
      final document = await widget.session.repository.file(kind, args);
      if (!mounted) return;
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save school document',
        fileName: document.fileName ?? name,
        bytes: document.bytes,
      );
      if (mounted && saved != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Document saved.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  List<Widget> rowActions(
    String collection,
    Map<String, dynamic> row,
    Map<String, dynamic> contextData,
  ) {
    final user = widget.session.user;
    if (user == null) return [];
    final id = row['id']?.toString();
    final result = <Widget>[];
    void link(
      String title,
      String module,
      Map<String, String> args, [
      IconData icon = Icons.arrow_forward,
    ]) {
      result.add(
        TextButton.icon(
          onPressed: () => detail(module, title, args),
          icon: Icon(icon, size: 18),
          label: Text(title),
        ),
      );
    }

    if (collection == 'courses') {
      final subject = (row['subject_id'] ?? row['id'])?.toString();
      final section = row['section_id']?.toString();
      if (subject != null && user.userType == 'Student') {
        link('Open course', 'student-course', {'subject_id': subject});
      }
      if (subject != null && section != null && user.userType == 'Teacher') {
        link('Open course', 'teacher-course', {
          'subject_id': subject,
          'section_id': section,
        });
      }
    }
    if (collection == 'teachers' && id != null && user.userType == 'FA') {
      link('Academic profile', 'teacher-profile', {'teacher_id': id});
      link('Review availability', 'availability-review', {'teacher_id': id});
    }
    if (collection == 'assignments' &&
        id != null &&
        user.userType == 'Teacher') {
      link('Review submissions', 'submissions', {'assignment_id': id});
    }
    if (collection == 'applications' &&
        id != null &&
        user.userType == 'IT_Admin') {
      link('Review application', 'admission', {'application_id': id});
    }
    if (collection == 'students' && id != null && widget.id == 'documents') {
      link('Academic documents', 'student-document', {'student_id': id});
    }
    if ((collection == 'students' || collection == 'student') &&
        id != null &&
        [
          'IT_Admin',
          'Principal',
          'FA',
          'Finance',
          'Teacher',
          'Student',
        ].contains(user.userType)) {
      if (['IT_Admin', 'Principal', 'Student'].contains(user.userType)) {
        link('Report card', 'report-card', {'student_id': id});
        if (user.userType == 'Student') {
          result.add(
            TextButton.icon(
              onPressed: () => download('results-export', {
                'student_id': id,
              }, 'results-$id.csv'),
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('Export results CSV'),
            ),
          );
        }
      }
      if ([
        'IT_Admin',
        'Finance',
        'Principal',
        'Student',
      ].contains(user.userType)) {
        link('Fee challan', 'challan', {'student_id': id});
      }
      if ([
        'IT_Admin',
        'Principal',
        'FA',
        'Teacher',
        'Student',
      ].contains(user.userType)) {
        link('Conduct & achievements', 'conduct', {'student_id': id});
      }
    }
    if (collection == 'students' &&
        id != null &&
        widget.id == 'board-results') {
      link('Enter board marks', 'board-student', {
        'student_id': id,
        'batch_id': widget.args['batch_id']!,
      });
    }
    if (collection == 'materials' &&
        id != null &&
        ['Teacher', 'Student'].contains(user.userType)) {
      result.add(
        TextButton.icon(
          onPressed: () => download('teacher-material', {
            'material_id': id,
          }, 'material-$id.pdf'),
          icon: const Icon(Icons.download),
          label: const Text('Download'),
        ),
      );
      result.add(
        TextButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  AiAssistantScreen(api: widget.session.api, materialId: id),
            ),
          ),
          icon: const Icon(Icons.auto_awesome),
          label: const Text('Ask about document'),
        ),
      );
    }
    if (collection == 'submissions' && id != null) {
      result.add(
        TextButton.icon(
          onPressed: () => download(
            user.userType == 'Teacher'
                ? 'teacher-submission'
                : 'student-submission',
            {'submission_id': id},
            'submission-$id.pdf',
          ),
          icon: const Icon(Icons.download),
          label: const Text('Download attachment'),
        ),
      );
    }
    if (collection == 'homework_submissions' && id != null) {
      result.add(
        TextButton.icon(
          onPressed: () => download('homework-submission', {
            'submission_id': id,
          }, 'homework-$id.pdf'),
          icon: const Icon(Icons.download),
          label: const Text('Download homework'),
        ),
      );
    }
    if (user.userType == 'Student' &&
        row['submission_id'] != null &&
        ['assignments', 'homework_list'].contains(collection)) {
      result.add(
        TextButton.icon(
          onPressed: () => download(
            collection == 'homework_list'
                ? 'homework-submission'
                : 'student-submission',
            {'submission_id': row['submission_id'].toString()},
            'submission.pdf',
          ),
          icon: const Icon(Icons.download),
          label: const Text('Download my submission'),
        ),
      );
    }
    if (collection == 'documents' && id != null && widget.id == 'admission') {
      result.add(
        TextButton.icon(
          onPressed: () => download('admission-document', {
            'document_id': id,
          }, 'admission-document-$id.pdf'),
          icon: const Icon(Icons.download),
          label: const Text('Download document'),
        ),
      );
    }
    if (collection == 'students' &&
        widget.id == 'documents' &&
        id != null &&
        user.userType == 'IT_Admin') {
      link('Verify documents', 'verification', {'student_id': id});
    }
    if (collection == 'batches' && id != null) {
      link('Open batch', 'board-batch', {'batch_id': id});
      link('Results', 'board-results', {'batch_id': id});
      link('CSV import', 'board-import', {'batch_id': id});
    }
    if (collection == 'documents' &&
        widget.id == 'verification' &&
        id != null) {
      result.add(
        TextButton.icon(
          onPressed: () =>
              download('student-document', {'doc_id': id}, 'document-$id.pdf'),
          icon: const Icon(Icons.download),
          label: const Text('Download document'),
        ),
      );
    }
    for (final entry in row.entries.where((e) => e.key.startsWith('link_'))) {
      final uri = Uri.tryParse(entry.value.toString());
      if (uri != null && uri.scheme == 'https' && uri.host == 'wa.me') {
        result.add(
          TextButton.icon(
            onPressed: () async {
              try {
                if (!await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                )) {
                  throw ApiException('No messaging application is available.');
                }
              } catch (error) {
                if (mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(error.toString())));
                }
              }
            },
            icon: const Icon(Icons.message_outlined),
            label: Text(label(entry.key.replaceFirst('link_', ''))),
          ),
        );
      }
    }
    if (collection == 'salary_items' &&
        user.userType == 'Teacher' &&
        row['month_year'] != null) {
      link('Salary slip', 'my-salary-slip', {
        'month_year': row['month_year'].toString(),
      });
    }
    if (['teachers', 'payroll_rows'].contains(collection) &&
        user.userType == 'Finance' &&
        id != null) {
      link('Salary slip', 'salary-slip', {
        'teacher_id': id,
        'month_year':
            (contextData['month_year'] ??
                    DateTime.now().toIso8601String().substring(0, 7))
                .toString(),
      });
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title),
      actions: [
        IconButton(
          onPressed: refresh,
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: data,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return LiveError(error: snapshot.error!, retry: refresh);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final payload = snapshot.data!;
        final cached = payload['read_only_cache'] == true;
        final contextData = payload['data'] as Map<String, dynamic>? ?? {};
        return RefreshIndicator(
          onRefresh: () async {
            refresh();
            await data;
          },
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (cached)
                Card(
                  color: Theme.of(context).colorScheme.tertiaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Offline · Read-only cached data\nLast loaded ${payload['cached_at']}',
                    ),
                  ),
                ),
              if ((payload['filters'] as List? ?? []).isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => filter(payload),
                    icon: const Icon(Icons.filter_alt_outlined),
                    label: const Text('Filter records'),
                  ),
                ),
              if (!cached)
                if ([
                  'report-card',
                  'challan',
                  'salary-slip',
                  'my-salary-slip',
                ].contains(widget.id))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: FilledButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => DocumentPreviewScreen(
                            title: widget.title,
                            data: contextData,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('Preview / print / share PDF'),
                    ),
                  ),
              if (!cached)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: (payload['actions'] as List? ?? [])
                      .cast<Map<String, dynamic>>()
                      .map(
                        (a) => FilledButton.tonalIcon(
                          onPressed: () => action(a, payload),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: Text(a['title']),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 18),
              if (contextData.isEmpty) const Text('No records available.'),
              for (final entry in contextData.entries)
                if (![
                  'calendar_weeks',
                  'events_by_day',
                  'form_data',
                ].contains(entry.key))
                  _DataGroup(
                    name: entry.key,
                    value: entry.value,
                    rowActions: cached
                        ? (_, _) => []
                        : (key, row) => rowActions(key, row, contextData),
                  ),
            ],
          ),
        );
      },
    ),
  );
}

class _DataGroup extends StatelessWidget {
  const _DataGroup({
    required this.name,
    required this.value,
    required this.rowActions,
  });
  final String name;
  final dynamic value;
  final List<Widget> Function(String, Map<String, dynamic>) rowActions;
  @override
  Widget build(BuildContext context) {
    if (value == null || value is List && (value as List).isEmpty) {
      return const SizedBox.shrink();
    }
    if (value is List) {
      final rows = value as List;
      return Card(
        child: ExpansionTile(
          title: Text('${label(name)} (${rows.length})'),
          initiallyExpanded: [
            'students',
            'courses',
            'assignments',
            'notices',
            'books',
            'submissions',
            'applications',
            'salary_items',
          ].contains(name),
          children: [
            for (final row in rows)
              if (row is Map<String, dynamic>)
                _RecordCard(row: row, actions: rowActions(name, row))
              else
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(row.toString()),
                ),
          ],
        ),
      );
    }
    if (value is Map<String, dynamic>) {
      final numbers = (value as Map<String, dynamic>).entries
          .where((e) => e.value is num)
          .toList();
      if (name == 'stats' && numbers.isNotEmpty) {
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: numbers
              .map(
                (e) => SizedBox(
                  width: 155,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${e.value}',
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(color: SchoolColors.primary),
                          ),
                          Text(label(e.key)),
                        ],
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        );
      }
      if (name == 'grade_counts' && numbers.isNotEmpty) {
        final total = numbers.fold<num>(0, (sum, e) => sum + (e.value as num));
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Text('Grade distribution'),
                for (final e in numbers)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${e.key}: ${e.value}'),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: total == 0 ? 0 : (e.value as num) / total,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      }
      return Card(
        child: ExpansionTile(
          title: Text(label(name)),
          initiallyExpanded: ['student', 'stats', 'course_info'].contains(name),
          children: [_RecordCard(row: value, actions: rowActions(name, value))],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
      child: Text(
        '${label(name)}: ${value is bool ? (value ? 'Yes' : 'No') : value}',
      ),
    );
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({required this.row, this.actions = const []});
  final Map<String, dynamic> row;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.all(8),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      border: Border.all(
        color: Theme.of(context).dividerColor.withValues(alpha: .3),
      ),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (row['verification_url'] is String)
          Center(
            child: QrImageView(
              data: row['verification_url'],
              size: 190,
              backgroundColor: Colors.white,
            ),
          ),
        for (final entry in row.entries)
          if (entry.value != null && entry.value != '')
            if (entry.value is List || entry.value is Map)
              _DataGroup(
                name: entry.key,
                value: entry.value,
                rowActions: (_, _) => [],
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: SelectableText('${label(entry.key)}: ${entry.value}'),
              ),
        if (actions.isNotEmpty) Wrap(spacing: 8, children: actions),
      ],
    ),
  );
}

class LiveFormScreen extends StatefulWidget {
  const LiveFormScreen({
    super.key,
    required this.session,
    required this.module,
    required this.action,
    required this.args,
    required this.data,
  });
  final LiveSession session;
  final String module;
  final Map<String, dynamic> action;
  final Map<String, String> args;
  final Map<String, dynamic> data;
  @override
  State<LiveFormScreen> createState() => _LiveFormScreenState();
}

class _LiveFormScreenState extends State<LiveFormScreen> {
  final form = GlobalKey<FormState>();
  final values = <String, dynamic>{};
  final files = <String, ({String name, Uint8List bytes})>{};
  bool busy = false;
  String? error;
  late final List<Map<String, dynamic>> specs;

  @override
  void initState() {
    super.initState();
    specs = (widget.action['fields'] as List)
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    for (final spec in specs) {
      if (spec['name'] == 'available_slots') {
        final days = widget.data['days'] as List? ?? [];
        final periods = widget.data['periods'] as List? ?? [];
        final counts = widget.data['period_counts'] as Map? ?? {};
        spec['type'] = 'multi';
        spec['options'] = [
          for (final day in days)
            for (final period in periods.whereType<Map>())
              if (counts[day] == null ||
                  (period['period'] as num) <= (counts[day] as num))
                '$day|${period['period']}',
        ];
        spec['initial'] = [
          for (final slot
              in (widget.data['selected_slots'] as List? ?? [])
                  .whereType<List>())
            slot.join('|'),
        ];
      }
    }
    final action = widget.action['id'];
    final students = (widget.data['students'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (widget.module == 'teacher-course' &&
        ['attendance', 'marks'].contains(action)) {
      values['student_ids'] = students.map((s) => s['id'].toString()).toList();
      for (final student in students) {
        specs.add({
          'name': '${action == 'marks' ? 'marks' : 'status'}_${student['id']}',
          'label': '${student['roll_number'] ?? ''} ${student['name']}',
          'type': action == 'marks' ? 'number' : 'select',
          'required': true,
          if (action != 'marks')
            'options': ['Present', 'Absent', 'Late', 'Leave'],
          if (action != 'marks' && student['today_status'] != null)
            'initial': student['today_status'],
        });
        if (action == 'attendance') {
          specs.addAll([
            {
              'name': 'half_day_${student['id']}',
              'label': 'Attendance duration · ${student['name']}',
              'type': 'select',
              'required': false,
              'initial': '0',
              'options': ['0', '1'],
              'option_labels': {'0': 'Full day', '1': 'Half day (present)'},
            },
            {
              'name': 'attendance_note_${student['id']}',
              'label': 'Attendance note · ${student['name']}',
              'type': 'multiline',
              'required': false,
            },
          ]);
        }
      }
    }
    if (widget.module == 'teacher-attendance') {
      for (final teacher
          in (widget.data['teachers'] as List? ?? []).whereType<Map>()) {
        specs.add({
          'name': 'status_${teacher['id']}',
          'label': teacher['name'],
          'type': 'select',
          'required': true,
          'options': ['Present', 'Absent', 'Late', 'Leave'],
        });
      }
    }
    if (widget.module == 'override') {
      for (final record
          in (widget.data['attendance_records'] as List? ?? [])
              .whereType<Map>()) {
        specs.add({
          'name': 'status_${record['id']}',
          'label': '${record['student_name']} (currently ${record['status']})',
          'type': 'select',
          'required': true,
          'options': ['Present', 'Absent', 'Late', 'Leave'],
        });
      }
    }
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    form.currentState!.save();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.session.repository.act(
        widget.module,
        widget.action['id'],
        {...widget.args, ...values},
        files,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (result['message'] ?? 'Saved to the school server.').toString(),
          ),
        ),
      );
      if (result['data'] is Map<String, dynamic>) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(widget.action['title']),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 480,
                child: _RecordCard(row: result['data']),
              ),
            ),
            actions: [
              if (result['data']['verification_url'] != null)
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => DocumentPreviewScreen(
                        title: widget.action['title'],
                        data: result['data'],
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Certificate PDF'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.action['title'])),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text('Changes are saved to your school’s live records.'),
            const SizedBox(height: 20),
            Form(
              key: form,
              child: Column(
                children: [
                  for (final spec in specs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: NativeApiField(
                        spec: spec,
                        data: widget.data,
                        enabled: !busy,
                        initial:
                            widget.args[spec['name']] ??
                            (spec['initial'] is String
                                ? spec['initial'] as String
                                : null),
                        onSave: (v) => values[spec['name']] = v,
                        onFile: (name, bytes) =>
                            files[spec['name']] = (name: name, bytes: bytes),
                      ),
                    ),
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            FilledButton.icon(
              onPressed: busy ? null : submit,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(busy ? 'Saving…' : 'Save to school'),
            ),
          ],
        ),
      ),
    ),
  );
}

class NativeApiField extends StatefulWidget {
  const NativeApiField({
    super.key,
    required this.spec,
    required this.data,
    required this.enabled,
    required this.onSave,
    this.onFile,
    this.initial,
  });
  final Map<String, dynamic> spec;
  final Map<String, dynamic> data;
  final bool enabled;
  final void Function(dynamic) onSave;
  final void Function(String, Uint8List)? onFile;
  final String? initial;
  @override
  State<NativeApiField> createState() => _NativeFieldState();
}

class _NativeFieldState extends State<NativeApiField> {
  late final controller = TextEditingController(text: widget.initial);
  String? selectedFile;
  late final Set<String> selected = (widget.spec['initial'] as List? ?? [])
      .map((v) => v.toString())
      .toSet();
  bool picking = false;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> pickDateOrTime() async {
    if (widget.spec['type'] == 'time') {
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
      );
      if (time != null) {
        controller.text =
            '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
      }
    } else {
      final date = await showDatePicker(
        context: context,
        initialDate: DateTime.tryParse(controller.text) ?? DateTime.now(),
        firstDate: DateTime(1900),
        lastDate: DateTime(2100),
      );
      if (date != null) {
        controller.text = date.toIso8601String().substring(
          0,
          widget.spec['type'] == 'month' ? 7 : 10,
        );
      }
    }
  }

  Future<void> pickFile() async {
    setState(() => picking = true);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'pdf',
          'docx',
          'pptx',
          'png',
          'jpg',
          'jpeg',
          'txt',
          'csv',
        ],
      );
      if (picked.isEmpty || !mounted) return;
      final file = picked.first;
      if ((await file.length() ?? 0) > 16 * 1024 * 1024) {
        throw ApiException('Choose a readable file smaller than 16 MB.');
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      widget.onFile?.call(file.name, bytes);
      setState(() => selectedFile = file.name);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final type = spec['type'];
    final name = spec['name'] as String;
    final title = spec['label'] as String;
    String? validate(String? v) =>
        spec['required'] == true ? requiredText(v) : null;
    if (type == 'file') {
      return FormField<String>(
        validator: (_) => validate(selectedFile),
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OutlinedButton.icon(
              onPressed: !widget.enabled || picking ? null : pickFile,
              icon: const Icon(Icons.attach_file),
              label: Text(selectedFile ?? title),
            ),
            if (state.hasError)
              Text(
                state.errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      );
    }
    final options = (spec['options'] as List? ?? [])
        .map((v) => v.toString())
        .toList();
    if (type == 'multi' && options.isNotEmpty) {
      return FormField<Set<String>>(
        validator: (_) => spec['required'] == true && selected.isEmpty
            ? 'Choose at least one option'
            : null,
        onSaved: (_) => widget.onSave(selected.toList()),
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: options
                  .map(
                    (option) => FilterChip(
                      label: Text(label(option.replaceAll('|', ' · Period '))),
                      selected: selected.contains(option),
                      onSelected: widget.enabled
                          ? (checked) => setState(() {
                              checked
                                  ? selected.add(option)
                                  : selected.remove(option);
                            })
                          : null,
                    ),
                  )
                  .toList(),
            ),
            if (state.hasError)
              Text(
                state.errorText!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      );
    }
    final source = switch (name) {
      'teacher_id' => 'teachers',
      'student_id' => 'students',
      'grade_id' || 'applied_grade_id' => 'grades',
      'section_id' => 'sections',
      'subject_id' => 'subjects',
      'book_id' => 'books',
      'assignment_id' => 'assignments',
      'notice_id' => 'notices',
      'application_id' => 'applications',
      'submission_id' => 'submissions',
      'issue_id' => 'issues',
      'user_id' => 'users',
      'school_id' => 'schools',
      _ => '',
    };
    final sourceRows =
        widget.data[source] ??
        (name == 'teacher_id' ? widget.data['payroll_rows'] : null);
    final rows = (sourceRows is List ? sourceRows : [])
        .whereType<Map>()
        .where((r) => r['id'] != null)
        .toList();
    if (type == 'select' || (rows.isNotEmpty && type == 'number')) {
      final choices = options.isNotEmpty
          ? {
              for (final v in options)
                v: (spec['option_labels'] as Map?)?[v]?.toString() ?? v,
            }
          : {
              for (final r in rows)
                r['id'].toString():
                    '${r['name'] ?? r['title'] ?? r['full_name'] ?? r['subject_name'] ?? r['username'] ?? r['id']} (#${r['id']})',
            };
      return DropdownButtonFormField<String>(
        initialValue: choices.containsKey(widget.initial)
            ? widget.initial
            : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: title),
        validator: validate,
        items: choices.entries
            .map(
              (e) => DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
            )
            .toList(),
        onChanged: widget.enabled ? (v) {} : null,
        onSaved: (v) {
          if (v != null) widget.onSave(v);
        },
      );
    }
    return TextFormField(
      controller: controller,
      enabled: widget.enabled,
      obscureText: type == 'password',
      maxLines: type == 'multiline' ? 4 : 1,
      keyboardType: type == 'number'
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : type == 'multiline'
          ? TextInputType.multiline
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: title,
        suffixIcon: ['date', 'month', 'time'].contains(type)
            ? IconButton(
                tooltip: 'Choose $title',
                onPressed: widget.enabled ? pickDateOrTime : null,
                icon: Icon(
                  type == 'time'
                      ? Icons.schedule
                      : Icons.calendar_month_outlined,
                ),
              )
            : null,
        helperText: switch (type) {
          'date' => 'YYYY-MM-DD',
          'month' => 'YYYY-MM',
          'time' => 'HH:MM (24 hour)',
          'multi' => 'Comma-separated roles: ${options.join(', ')}',
          'ids' => 'Comma-separated values',
          _ => null,
        },
      ),
      validator: (v) {
        final error = validate(v);
        if (error != null || v == null || v.isEmpty) return error;
        if (type == 'number' &&
            (num.tryParse(v) == null || !num.parse(v).isFinite)) {
          return 'Enter a valid number';
        }
        if (type == 'date' &&
            (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v) ||
                DateTime.tryParse(v) == null)) {
          return 'Use YYYY-MM-DD';
        }
        if (type == 'date' &&
            DateTime.parse(v).toIso8601String().substring(0, 10) != v) {
          return 'Choose a valid calendar date';
        }
        if (type == 'month' &&
            !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(v)) {
          return 'Use YYYY-MM';
        }
        return null;
      },
      onSaved: (v) {
        if (v == null || v.isEmpty) return;
        widget.onSave(
          ['ids', 'multi'].contains(type)
              ? v
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList()
              : v,
        );
      },
    );
  }
}

class _FilterScreen extends StatefulWidget {
  const _FilterScreen({required this.fields, required this.values});
  final List<Map<String, dynamic>> fields;
  final Map<String, String> values;
  @override
  State<_FilterScreen> createState() => _FilterScreenState();
}

class _FilterScreenState extends State<_FilterScreen> {
  final form = GlobalKey<FormState>();
  final values = <String, dynamic>{};
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Filter records')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Form(
          key: form,
          child: Column(
            children: [
              for (final field in widget.fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: NativeApiField(
                    spec: field,
                    data: const {},
                    enabled: true,
                    initial: widget.values[field['name']],
                    onSave: (v) => values[field['name']] = v,
                  ),
                ),
            ],
          ),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              form.currentState!.save();
              Navigator.pop(context, values);
            }
          },
          child: const Text('Apply filters'),
        ),
      ],
    ),
  );
}

class LiveError extends StatelessWidget {
  const LiveError({super.key, required this.error, required this.retry});
  final Object error;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.cloud_off,
            size: 48,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 16),
          Text(error.toString(), textAlign: TextAlign.center),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: retry,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}

class _Profile extends StatefulWidget {
  const _Profile({required this.session});
  final LiveSession session;
  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  bool busy = false;
  String? error;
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

  Future<void> changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    final confirm = TextEditingController();
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Change password'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: current,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
              ),
              TextField(
                controller: next,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
              ),
              TextField(
                controller: confirm,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm password',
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
      if (accepted == true) {
        await run(
          () => widget.session.api.changePassword(
            currentPassword: current.text,
            newPassword: next.text,
            confirmPassword: confirm.text,
          ),
        );
      }
    } finally {
      current.dispose();
      next.dispose();
      confirm.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    if (user == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Center(child: SchoolLogo(size: 70)),
        const SizedBox(height: 24),
        Text(user.username, style: Theme.of(context).textTheme.headlineMedium),
        Text('${user.schoolName} (${user.schoolCode})'),
        Text(user.email),
        const SizedBox(height: 24),
        if (user.availableRoles.length > 1)
          DropdownButtonFormField<String>(
            initialValue: user.userType,
            decoration: const InputDecoration(labelText: 'Active role'),
            items: user.availableRoles
                .map((r) => DropdownMenuItem(value: r, child: Text(label(r))))
                .toList(),
            onChanged: busy
                ? null
                : (role) {
                    if (role != null) {
                      run(() => widget.session.switchRole(role));
                    }
                  },
          ),
        const SizedBox(height: 20),
        if (user.isSuperAdmin)
          OutlinedButton.icon(
            onPressed: busy
                ? null
                : () => run(() async {
                    await widget.session.api.postJson(
                      '/api/mobile/v1/platform',
                      {},
                    );
                    await widget.session.refreshIdentity();
                  }),
            icon: const Icon(Icons.admin_panel_settings_outlined),
            label: const Text('Return to platform workspace'),
          ),
        OutlinedButton.icon(
          onPressed: busy ? null : changePassword,
          icon: const Icon(Icons.lock_reset),
          label: const Text('Change password'),
        ),
        if (error != null)
          Padding(padding: const EdgeInsets.all(12), child: Text(error!)),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: busy ? null : () => run(widget.session.logout),
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
        const SizedBox(height: 20),
        const Text(
          'Sessions are stored using device secure storage. No passwords are saved.',
        ),
      ],
    );
  }
}

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key, required this.api, this.materialId});
  final ApiService api;
  final String? materialId;
  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final input = TextEditingController();
  final history = <Map<String, String>>[];
  bool busy = false;
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final text = input.text.trim();
    if (text.isEmpty || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.postJson('/ai/chat/send', {
        'message': text,
        'history': history,
        if (widget.materialId != null) 'material_id': widget.materialId,
      });
      if (mounted) {
        setState(() {
          history.add({'role': 'user', 'content': text});
          history.add({
            'role': 'assistant',
            'content':
                (result['reply'] ??
                        const JsonEncoder.withIndent('  ').convert(result))
                    .toString(),
          });
          input.clear();
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.materialId == null ? 'Academic AI assistant' : 'Document Q&A',
      ),
    ),
    body: Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'Ask an academic question, request a summary, a practice quiz, or a study plan.',
                  ),
                ),
              ),
              for (final item in history)
                Card(
                  color: item['role'] == 'user'
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: SelectableText(item['content']!),
                  ),
                ),
              if (error != null)
                Padding(padding: const EdgeInsets.all(12), child: Text(error!)),
              if (busy) const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: input,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 4000,
                    enabled: !busy,
                    decoration: const InputDecoration(
                      labelText: 'Ask your assistant',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: busy ? null : send,
                  icon: const Icon(Icons.send),
                  tooltip: 'Send',
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
