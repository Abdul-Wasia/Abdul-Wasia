import 'package:flutter/material.dart';

import '../data_repository.dart';
import '../local_database.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const _managerRoles = {'IT_Admin', 'Principal', 'FA'};

  List<Map<String, Object?>> _books = [];
  List<Map<String, Object?>> _issues = [];
  List<Map<String, Object?>> _borrowers = [];
  bool _loading = true;
  String? _error;

  bool get _canManage => _managerRoles.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final books = await widget.repository.getLibraryBooks(widget.user);
      final issues = await widget.repository.getLibraryIssues(widget.user);
      final borrowers = _canManage
          ? await widget.repository.getUsers(widget.user, role: 'Student')
          : <Map<String, Object?>>[];
      if (!mounted) return;
      setState(() {
        _books = books;
        _issues = issues;
        _borrowers = borrowers
            .where((user) => user['active'] == 1)
            .toList(growable: false);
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

  Future<void> _addBook() async {
    final formKey = GlobalKey<FormState>();
    final titleController = TextEditingController();
    final authorController = TextEditingController();
    final isbnController = TextEditingController();
    final categoryController = TextEditingController(text: 'General');
    final shelfController = TextEditingController();
    final copiesController = TextEditingController(text: '1');

    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add library book'),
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
                  controller: authorController,
                  decoration: const InputDecoration(labelText: 'Author'),
                ),
                TextFormField(
                  controller: isbnController,
                  decoration: const InputDecoration(labelText: 'ISBN'),
                ),
                TextFormField(
                  controller: categoryController,
                  decoration: const InputDecoration(labelText: 'Category'),
                ),
                TextFormField(
                  controller: shelfController,
                  decoration: const InputDecoration(labelText: 'Shelf'),
                ),
                TextFormField(
                  controller: copiesController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Total copies'),
                  validator: (value) {
                    final copies = int.tryParse(value?.trim() ?? '');
                    if (copies == null || copies < 1 || copies > 500) {
                      return 'Enter a number from 1 to 500.';
                    }
                    return null;
                  },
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
                'title': titleController.text.trim(),
                'author': authorController.text.trim(),
                'isbn': isbnController.text.trim(),
                'category': categoryController.text.trim(),
                'shelf': shelfController.text.trim(),
                'copies': copiesController.text.trim(),
              });
            },
            child: const Text('Add book'),
          ),
        ],
      ),
    );
    titleController.dispose();
    authorController.dispose();
    isbnController.dispose();
    categoryController.dispose();
    shelfController.dispose();
    copiesController.dispose();

    if (values == null || !mounted) return;
    try {
      await widget.repository.addLibraryBook(
        widget.user,
        title: values['title']!,
        author: values['author']!,
        isbn: values['isbn']!,
        category: values['category']!,
        shelf: values['shelf']!,
        copies: int.parse(values['copies']!),
      );
      await _load();
      _showMessage('Book added.');
    } catch (e) {
      _showMessage('Could not add book: $e');
    }
  }

  Future<void> _issueBook(Map<String, Object?> book) async {
    if (_borrowers.isEmpty) {
      _showMessage('There are no active student accounts to issue to.');
      return;
    }

    int? borrowerId = _borrowers.first['id']! as int;
    DateTime dueDate = DateTime.now().add(const Duration(days: 14));
    final values = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Issue ${book['title']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: borrowerId,
                decoration: const InputDecoration(labelText: 'Student'),
                items: _borrowers
                    .map(
                      (user) => DropdownMenuItem(
                        value: user['id']! as int,
                        child: Text(user['full_name']! as String),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setDialogState(() => borrowerId = value),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  final selected = await showDatePicker(
                    context: context,
                    initialDate: dueDate,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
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
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: borrowerId == null
                  ? null
                  : () => Navigator.pop(context, {
                      'borrowerId': borrowerId,
                      'dueDate': _dateValue(dueDate),
                    }),
              child: const Text('Issue book'),
            ),
          ],
        ),
      ),
    );
    if (values == null || !mounted) return;
    try {
      await widget.repository.issueBook(
        widget.user,
        bookId: book['id']! as int,
        borrowerUserId: values['borrowerId']! as int,
        dueDate: values['dueDate']! as String,
      );
      await _load();
      _showMessage('Book issued.');
    } catch (e) {
      _showMessage('Could not issue book: $e');
    }
  }

  Future<void> _returnBook(Map<String, Object?> issue) async {
    final formKey = GlobalKey<FormState>();
    final fineController = TextEditingController(text: '0.00');
    final fine = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Return book'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: fineController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Fine (PKR)'),
            validator: (value) {
              final amount = double.tryParse(value?.trim() ?? '');
              if (amount == null || amount < 0 || !amount.isFinite) {
                return 'Enter a valid non-negative amount.';
              }
              return null;
            },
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
              Navigator.pop(context, double.parse(fineController.text.trim()));
            },
            child: const Text('Confirm return'),
          ),
        ],
      ),
    );
    fineController.dispose();
    if (fine == null || !mounted) return;
    try {
      await widget.repository.returnBook(
        widget.user,
        issue['id']! as int,
        fineMinor: (fine * 100).round(),
      );
      await _load();
      _showMessage('Book returned.');
    } catch (e) {
      _showMessage('Could not return book: $e');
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
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Library'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context),
          ),
          bottom: TabBar(
            tabs: [
              const Tab(text: 'Books'),
              Tab(text: 'Loans (${_issues.length})'),
            ],
          ),
        ),
        floatingActionButton: _canManage
            ? FloatingActionButton.extended(
                onPressed: _addBook,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add book'),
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
                      Text('Could not load the library: $_error'),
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
            : TabBarView(children: [_buildBooks(), _buildLoans()]),
      ),
    );
  }

  Widget _buildBooks() {
    if (_books.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: const [
            SizedBox(height: 180),
            Center(child: Text('No books in the library yet.')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: _books.length,
        itemBuilder: (context, index) {
          final book = _books[index];
          final available = book['available_copies']! as int;
          final total = book['total_copies']! as int;
          return Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.menu_book_rounded)),
              title: Text(
                book['title']! as String,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  [
                    if ((book['author'] as String? ?? '').isNotEmpty)
                      book['author']! as String,
                    book['category']! as String,
                    if ((book['shelf'] as String? ?? '').isNotEmpty)
                      'Shelf ${book['shelf']}',
                    '$available of $total available',
                    if ((book['isbn'] as String? ?? '').isNotEmpty)
                      'ISBN ${book['isbn']}',
                  ].join(' · '),
                ),
              ),
              isThreeLine: true,
              trailing: _canManage
                  ? IconButton(
                      tooltip: 'Issue book',
                      onPressed: available > 0 ? () => _issueBook(book) : null,
                      icon: const Icon(Icons.assignment_returned_outlined),
                    )
                  : Chip(
                      label: Text(
                        available > 0 ? 'Available' : 'Unavailable',
                        style: TextStyle(
                          color: available > 0
                              ? Colors.green.shade800
                              : Colors.red.shade800,
                        ),
                      ),
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLoans() {
    if (_issues.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: const [
            SizedBox(height: 180),
            Center(child: Text('No book loans yet.')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: _issues.length,
        itemBuilder: (context, index) {
          final issue = _issues[index];
          final isIssued = issue['status'] == 'Issued';
          final overdue = issue['is_overdue'] == 1;
          final fineMinor = issue['fine_minor']! as int;
          return Card(
            child: ListTile(
              leading: Icon(
                overdue ? Icons.warning_amber_rounded : Icons.book_outlined,
                color: overdue ? Colors.red : null,
              ),
              title: Text(
                issue['book_title']! as String,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text(
                '${issue['borrower_name']} · '
                '${isIssued ? 'Due' : 'Returned'} ${issue[isIssued ? 'due_date' : 'returned_date']}'
                '${fineMinor > 0 ? ' · Fine PKR ${(fineMinor / 100).toStringAsFixed(2)}' : ''}',
              ),
              trailing: _canManage && isIssued
                  ? IconButton(
                      tooltip: 'Return book',
                      onPressed: () => _returnBook(issue),
                      icon: const Icon(Icons.assignment_return_rounded),
                    )
                  : Chip(
                      label: Text(
                        overdue
                            ? 'Overdue'
                            : isIssued
                            ? 'Issued'
                            : 'Returned',
                        style: TextStyle(
                          color: overdue
                              ? Colors.red.shade800
                              : isIssued
                              ? Colors.orange.shade900
                              : Colors.green.shade800,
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
