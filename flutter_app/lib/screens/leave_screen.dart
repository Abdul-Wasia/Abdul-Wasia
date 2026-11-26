import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data_repository.dart';
import '../local_database.dart';

class LeaveScreen extends StatefulWidget {
  const LeaveScreen({
    required this.repository,
    required this.user,
    this.studentRequestsOnly = false,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;
  final bool studentRequestsOnly;

  @override
  State<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends State<LeaveScreen> {
  List<Map<String, Object?>> _leave = [];
  bool _loading = true;
  String? _error;

  bool get _canRequest =>
      !widget.studentRequestsOnly &&
      (widget.user.role == 'Student' || widget.user.role == 'Teacher');
  bool get _canReview =>
      const {'FA', 'Principal', 'Finance'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = widget.studentRequestsOnly
          ? await widget.repository.getStudentLeaveRequests(widget.user)
          : await widget.repository.getLeaveRequests(widget.user);
      if (!mounted) return;
      setState(() {
        _leave = rows;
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

  Future<void> _createLeave() async {
    final typeCtrl = TextEditingController(text: 'Personal');
    final fromCtrl = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 10),
    );
    final toCtrl = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 10),
    );
    final reasonCtrl = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Request Leave'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: typeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Leave type (e.g. Sick)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: fromCtrl,
                decoration: const InputDecoration(
                  labelText: 'From (YYYY-MM-DD)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: toCtrl,
                decoration: const InputDecoration(
                  labelText: 'To (YYYY-MM-DD)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(labelText: 'Reason'),
                maxLines: 3,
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
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (created != true || !mounted) return;
    try {
      await widget.repository.createLeaveRequest(
        widget.user,
        leaveType: typeCtrl.text,
        startDate: fromCtrl.text.trim(),
        endDate: toCtrl.text.trim(),
        reason: reasonCtrl.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Leave request submitted.')),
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

  Future<void> _review(Map<String, Object?> item, String status) async {
    final id = item['id'] as int?;
    if (id == null) return;
    final noteCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$status leave request'),
        content: TextField(
          controller: noteCtrl,
          decoration: const InputDecoration(labelText: 'Review note'),
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(status),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.reviewLeaveRequest(
        widget.user,
        id,
        status: status,
        note: noteCtrl.text,
      );
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed: $e')),
        );
      }
    }
  }

  Future<void> _cancel(Map<String, Object?> item) async {
    final id = item['id'] as int?;
    if (id == null) return;
    try {
      await widget.repository.cancelLeaveRequest(widget.user, id);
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
        title: Text(
          widget.studentRequestsOnly
              ? 'Student Leave Requests'
              : 'Leave Requests',
        ),
      ),
      floatingActionButton: _canRequest
          ? FloatingActionButton.extended(
              onPressed: _createLeave,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Request'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _leave.isEmpty
          ? const Center(child: Text('No leave requests.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _leave.length,
                itemBuilder: (context, index) {
                  final item = _leave[index];
                  final status = item['status'] as String? ?? 'Pending';
                  final pending = status == 'Pending';
                  final mine = item['requester_user_id'] == widget.user.id;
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
                                Icons.event_note_rounded,
                                color: Colors.orange,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${item['leave_type']} leave · '
                                  '${item['requester_name'] ?? 'Requester'}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Chip(
                                label: Text(status),
                                backgroundColor: _statusColor(
                                  status,
                                ).withValues(alpha: 0.15),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${item['start_date']} → ${item['end_date']}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if ((item['reason'] as String? ?? '').isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(item['reason'] as String),
                          ],
                          if ((item['review_note'] as String? ?? '')
                              .isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Review: ${item['review_note']} '
                              '(${item['reviewed_by_name'] ?? ''})',
                              style: const TextStyle(
                                fontSize: 12,
                                color: SchoolColors.muted,
                              ),
                            ),
                          ],
                          if (pending && (_canReview || mine)) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (mine)
                                  TextButton(
                                    onPressed: () => _cancel(item),
                                    child: const Text('Cancel'),
                                  ),
                                if (_canReview) ...[
                                  TextButton(
                                    onPressed: () => _review(item, 'Rejected'),
                                    child: const Text('Reject'),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton(
                                    onPressed: () => _review(item, 'Approved'),
                                    child: const Text('Approve'),
                                  ),
                                ],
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
    );
  }

  Color _statusColor(String status) => switch (status) {
    'Approved' => Colors.green,
    'Rejected' => Colors.red,
    'Cancelled' => Colors.grey,
    _ => Colors.blue,
  };
}
