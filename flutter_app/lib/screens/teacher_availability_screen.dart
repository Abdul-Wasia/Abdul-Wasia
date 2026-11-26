import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class TeacherAvailabilityScreen extends StatefulWidget {
  const TeacherAvailabilityScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<TeacherAvailabilityScreen> createState() =>
      _TeacherAvailabilityScreenState();
}

class _TeacherAvailabilityScreenState extends State<TeacherAvailabilityScreen> {
  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  List<Map<String, Object?>> _teachers = [];
  List<Map<String, Object?>> _slots = [];
  int? _teacherId;
  bool _loading = true;
  String? _error;

  bool get _isTeacher => widget.user.role == 'Teacher';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final teachers = _isTeacher
          ? <Map<String, Object?>>[]
          : await widget.repository.getUsers(widget.user, role: 'Teacher');
      final validIds = teachers.map((row) => row['id']! as int).toSet();
      final teacherId = _isTeacher
          ? widget.user.id
          : validIds.contains(_teacherId)
          ? _teacherId
          : teachers.isEmpty
          ? null
          : teachers.first['id']! as int;
      final slots = teacherId == null
          ? <Map<String, Object?>>[]
          : await widget.repository.getTeacherAvailability(
              widget.user,
              teacherId: teacherId,
            );
      if (!mounted) return;
      setState(() {
        _teachers = teachers;
        _teacherId = teacherId;
        _slots = slots;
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

  Future<void> _addSlot() async {
    var day = _days.first;
    var start = const TimeOfDay(hour: 8, minute: 0);
    var end = const TimeOfDay(hour: 15, minute: 0);
    final noteController = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Set availability'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: day,
                  decoration: const InputDecoration(labelText: 'Day'),
                  items: _days
                      .map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => day = value);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Available from'),
                  trailing: Text(start.format(context)),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: start,
                    );
                    if (value != null) setDialogState(() => start = value);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Available until'),
                  trailing: Text(end.format(context)),
                  onTap: () async {
                    final value = await showTimePicker(
                      context: context,
                      initialTime: end,
                    );
                    if (value != null) setDialogState(() => end = value);
                  },
                ),
                TextField(
                  controller: noteController,
                  maxLength: 300,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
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
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) {
      noteController.dispose();
      return;
    }
    try {
      await widget.repository.saveTeacherAvailability(
        widget.user,
        day: day,
        startMinute: start.hour * 60 + start.minute,
        endMinute: end.hour * 60 + end.minute,
        note: noteController.text,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Availability saved.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    } finally {
      noteController.dispose();
    }
  }

  Future<void> _deleteSlot(int id) async {
    try {
      await widget.repository.deleteTeacherAvailability(widget.user, id);
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed: $e')));
      }
    }
  }

  String _timeLabel(Object? value) {
    if (value is! int) return '--:--';
    final hour = value ~/ 60;
    final minute = value % 60;
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final selectedTeacher = _teachers.where((row) => row['id'] == _teacherId);
    final teacherName = _isTeacher
        ? widget.user.name
        : selectedTeacher.isEmpty
        ? ''
        : selectedTeacher.first['full_name'] as String? ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(_isTeacher ? 'My Availability' : 'Teacher Availability'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: _isTeacher
          ? FloatingActionButton.extended(
              onPressed: _addSlot,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add time slot'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : Column(
              children: [
                if (!_isTeacher)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: DropdownButtonFormField<int>(
                      initialValue: _teacherId,
                      decoration: const InputDecoration(
                        labelText: 'Teacher',
                        border: OutlineInputBorder(),
                      ),
                      items: _teachers
                          .map(
                            (row) => DropdownMenuItem(
                              value: row['id']! as int,
                              child: Text(row['full_name']! as String),
                            ),
                          )
                          .toList(),
                      onChanged: _teachers.isEmpty
                          ? null
                          : (value) {
                              setState(() => _teacherId = value);
                              _load();
                            },
                    ),
                  ),
                if (teacherName.isNotEmpty)
                  ListTile(
                    title: Text(
                      teacherName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _isTeacher
                          ? 'Set the times you are available for scheduling.'
                          : 'Teacher availability submitted for review.',
                    ),
                  ),
                Expanded(
                  child: _teacherId == null
                      ? const Center(child: Text('No teachers found.'))
                      : _slots.isEmpty
                      ? const Center(
                          child: Text('No availability slots submitted.'),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: _slots.length,
                            itemBuilder: (context, index) {
                              final slot = _slots[index];
                              final id = slot['id']! as int;
                              return Card(
                                child: ListTile(
                                  leading: const Icon(Icons.schedule_rounded),
                                  title: Text(
                                    '${slot['day']} · '
                                    '${_timeLabel(slot['start_minute'])}–'
                                    '${_timeLabel(slot['end_minute'])}',
                                  ),
                                  subtitle:
                                      (slot['note'] as String? ?? '').isEmpty
                                      ? null
                                      : Text(slot['note']! as String),
                                  trailing: _isTeacher
                                      ? IconButton(
                                          tooltip: 'Remove slot',
                                          onPressed: () => _deleteSlot(id),
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                          ),
                                        )
                                      : null,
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
}
