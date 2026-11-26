import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class TimetableScreen extends StatefulWidget {
  const TimetableScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  List<Map<String, Object?>> _entries = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final entries = await widget.repository.getTimetable(widget.user);
      if (!mounted) return;
      setState(() {
        _entries = entries;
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

  String _dayOrder(String day) {
    switch (day) {
      case 'Monday': return '1';
      case 'Tuesday': return '2';
      case 'Wednesday': return '3';
      case 'Thursday': return '4';
      case 'Friday': return '5';
      case 'Saturday': return '6';
      default: return '7';
    }
  }

  @override
  Widget build(BuildContext context) {
    final sorted = List<Map<String, Object?>>.from(_entries)
      ..sort((a, b) {
        final da = _dayOrder(a['day'] as String? ?? '');
        final db = _dayOrder(b['day'] as String? ?? '');
        if (da != db) return da.compareTo(db);
        return (a['period'] as int? ?? 0).compareTo(b['period'] as int? ?? 0);
      });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Timetable'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error'))
              : _entries.isEmpty
                  ? const Center(child: Text('No timetable entries.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: sorted.length,
                      itemBuilder: (context, index) {
                        final entry = sorted[index];
                        return Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                (entry['subject'] as String? ?? 'X')[0].toUpperCase(),
                              ),
                            ),
                            title: Text(
                              entry['subject'] as String? ?? '',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            subtitle: Text(
                              '${entry['day']} · Period ${entry['period']} · ${entry['grade']}-${entry['section']} · ${entry['room']}',
                            ),
                            trailing: Text(
                              entry['teacher_name'] as String? ?? '',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        );
                      },
                    ),
    );
  }
}
