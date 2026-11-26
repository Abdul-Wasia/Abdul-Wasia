import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map<String, Object?>> _notifications = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final notifications = await widget.repository.getRecords(
        widget.user,
        'Notifications',
      );
      if (!mounted) return;
      setState(() {
        _notifications = notifications;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _notifications.isEmpty
          ? const Center(child: Text('No notifications.'))
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _notifications.length,
              itemBuilder: (context, index) {
                final notif = _notifications[index];
                final status = notif['status'] as String? ?? 'Open';
                return Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: status == 'Open'
                          ? Colors.blue.withValues(alpha: .2)
                          : Colors.grey.withValues(alpha: .2),
                      child: Text(
                        (notif['created_by_username'] as String? ?? 'N')[0]
                            .toUpperCase(),
                      ),
                    ),
                    title: Text(
                      notif['title'] as String? ?? '',
                      style: TextStyle(
                        fontWeight: status == 'Open'
                            ? FontWeight.w700
                            : FontWeight.normal,
                      ),
                    ),
                    subtitle: Text(
                      notif['details'] as String? ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Chip(
                      label: Text(
                        status,
                        style: TextStyle(
                          color: status == 'Open' ? Colors.blue : Colors.grey,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
