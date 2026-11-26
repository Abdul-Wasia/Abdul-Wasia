import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../data_repository.dart';
import '../local_database.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  List<Map<String, Object?>> _events = [];
  bool _loading = true;
  String? _error;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? _selectedDay;

  bool get _canManage =>
      const {'IT_Admin', 'Principal', 'FA'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await widget.repository.getCalendarEvents(widget.user);
      if (!mounted) return;
      setState(() {
        _events = rows;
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

  String _iso(DateTime day) => day.toIso8601String().substring(0, 10);

  bool _matchesDay(Map<String, Object?> event, DateTime day) {
    final start = event['event_date'] as String? ?? '';
    final end = event['end_date'] as String?;
    final key = _iso(day);
    if (end == null || end.isEmpty) return start == key;
    return key.compareTo(start) >= 0 && key.compareTo(end) <= 0;
  }

  List<Map<String, Object?>> _eventsForDay(DateTime day) =>
      _events.where((e) => _matchesDay(e, day)).toList();

  Future<void> _createEvent() async {
    final titleCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final dateCtrl = TextEditingController(
      text: _iso(_selectedDay ?? DateTime.now()),
    );
    var eventType = 'Event';
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create Event'),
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
                  controller: dateCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Date (YYYY-MM-DD)',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: eventType,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: const [
                    DropdownMenuItem(value: 'Event', child: Text('Event')),
                    DropdownMenuItem(value: 'Holiday', child: Text('Holiday')),
                    DropdownMenuItem(value: 'Exam', child: Text('Exam')),
                    DropdownMenuItem(value: 'Meeting', child: Text('Meeting')),
                  ],
                  onChanged: (value) =>
                      setDialogState(() => eventType = value ?? 'Event'),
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
      ),
    );
    if (created != true || !mounted) return;
    try {
      await widget.repository.createCalendarEvent(
        widget.user,
        title: titleCtrl.text,
        description: descCtrl.text,
        eventDate: dateCtrl.text.trim(),
        eventType: eventType,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Event created.')),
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

  Future<void> _deleteEvent(Map<String, Object?> event) async {
    final id = event['id'] as int?;
    if (id == null) return;
    try {
      await widget.repository.deleteCalendarEvent(widget.user, id);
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
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final firstWeekday = DateTime(_month.year, _month.month, 1).weekday % 7;
    final selected = _selectedDay;
    final listed = selected == null
        ? _events
        : _eventsForDay(selected);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Academic Calendar'),
        actions: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => setState(() {
              _month = DateTime(_month.year, _month.month - 1);
              _selectedDay = null;
            }),
          ),
          Center(
            child: Text(
              '${_monthName(_month.month)} ${_month.year}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () => setState(() {
              _month = DateTime(_month.year, _month.month + 1);
              _selectedDay = null;
            }),
          ),
        ],
      ),
      floatingActionButton: _canManage
          ? FloatingActionButton.extended(
              onPressed: _createEvent,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add event'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  color: SchoolColors.primary.withValues(alpha: 0.1),
                  child: Row(
                    children: [
                      for (final label in [
                        'Su',
                        'Mo',
                        'Tu',
                        'We',
                        'Th',
                        'Fr',
                        'Sa',
                      ])
                        Expanded(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: GridView.builder(
                    padding: const EdgeInsets.all(8),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          childAspectRatio: 1,
                        ),
                    itemCount: firstWeekday + daysInMonth,
                    itemBuilder: (context, index) {
                      if (index < firstWeekday) return const SizedBox();
                      final day = index - firstWeekday + 1;
                      final date = DateTime(_month.year, _month.month, day);
                      final count = _eventsForDay(date).length;
                      final today = DateTime.now();
                      final isToday = date.year == today.year &&
                          date.month == today.month &&
                          date.day == today.day;
                      final isSelected = selected != null &&
                          selected.year == date.year &&
                          selected.month == date.month &&
                          selected.day == date.day;
                      return InkWell(
                        onTap: () => setState(() => _selectedDay = date),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          margin: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? SchoolColors.primary
                                : isToday
                                ? SchoolColors.primary.withValues(alpha: 0.15)
                                : Colors.white,
                            border: Border.all(color: SchoolColors.border),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$day',
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : SchoolColors.text,
                                  fontWeight: isToday || isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                              if (count > 0)
                                Container(
                                  margin: const EdgeInsets.only(top: 3),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? Colors.white
                                        : SchoolColors.primary,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '$count',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                      color: isSelected
                                          ? SchoolColors.primary
                                          : Colors.white,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        selected == null
                            ? 'All events'
                            : 'Events on ${_iso(selected)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      if (selected != null)
                        TextButton(
                          onPressed: () =>
                              setState(() => _selectedDay = null),
                          child: const Text('Show all'),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: listed.isEmpty
                      ? const Center(child: Text('No events.'))
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                          itemCount: listed.length,
                          itemBuilder: (context, index) {
                            final event = listed[index];
                            return Card(
                              child: ListTile(
                                leading: Icon(
                                  _eventIcon(event['event_type'] as String?),
                                  color: SchoolColors.primary,
                                ),
                                title: Text(
                                  event['title'] as String? ?? 'Event',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                subtitle: Text(
                                  '${event['event_date']}'
                                  '${(event['description'] as String? ?? '').isEmpty ? '' : ' · ${event['description']}'}',
                                ),
                                trailing: _canManage
                                    ? IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                        ),
                                        onPressed: () => _deleteEvent(event),
                                      )
                                    : Chip(
                                        label: Text(
                                          event['event_type'] as String? ??
                                              'Event',
                                        ),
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

  IconData _eventIcon(String? type) => switch (type) {
    'Holiday' => Icons.beach_access_rounded,
    'Exam' => Icons.assignment_rounded,
    'Meeting' => Icons.groups_rounded,
    _ => Icons.event_rounded,
  };

  String _monthName(int month) => switch (month) {
    1 => 'January',
    2 => 'February',
    3 => 'March',
    4 => 'April',
    5 => 'May',
    6 => 'June',
    7 => 'July',
    8 => 'August',
    9 => 'September',
    10 => 'October',
    11 => 'November',
    12 => 'December',
    _ => '',
  };
}
