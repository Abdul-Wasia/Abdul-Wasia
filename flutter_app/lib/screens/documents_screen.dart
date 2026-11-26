import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../data_repository.dart';
import '../local_database.dart';

class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({
    required this.repository,
    required this.user,
    super.key,
  });

  final DataRepository repository;
  final LocalUser user;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  List<Map<String, Object?>> _documents = [];
  bool _loading = true;
  String? _error;

  bool get _canUpload => widget.user.role == 'Teacher';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final documents = await widget.repository.getDocuments(widget.user);
      if (!mounted) return;
      setState(() {
        _documents = documents;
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

  Future<void> _openDocument(int id) async {
    try {
      final path = await widget.repository.getDocumentPath(widget.user, id);
      await OpenFilex.open(path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open file: $e')),
      );
    }
  }

  Future<void> _uploadMaterial() async {
    final titleCtrl = TextEditingController();
    final descriptionCtrl = TextEditingController();
    final subjectCtrl = TextEditingController();
    final gradeCtrl = TextEditingController();
    final sectionCtrl = TextEditingController();
    Uint8List? bytes;
    String? fileName;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Upload Course Material'),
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
                  controller: descriptionCtrl,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: gradeCtrl,
                  decoration: const InputDecoration(labelText: 'Grade (e.g. 6)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: sectionCtrl,
                  decoration: const InputDecoration(labelText: 'Section (e.g. A)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: subjectCtrl,
                  decoration: const InputDecoration(labelText: 'Subject'),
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
                    final data = await file.readAsBytes();
                    setDialogState(() {
                      bytes = data;
                      fileName = file.name;
                    });
                  },
                  icon: const Icon(Icons.attach_file_rounded),
                  label: Text(fileName ?? 'Choose PDF/DOCX/PPTX/image'),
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
              child: const Text('Upload'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    if (bytes == null || fileName == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Choose a file to upload.')),
      );
      return;
    }
    try {
      await widget.repository.saveDocument(
        widget.user,
        title: titleCtrl.text,
        description: descriptionCtrl.text,
        grade: gradeCtrl.text,
        section: sectionCtrl.text,
        subject: subjectCtrl.text,
        fileName: fileName!,
        bytes: bytes!,
      );
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Material uploaded.')),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Documents'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      floatingActionButton: _canUpload
          ? FloatingActionButton.extended(
              onPressed: _uploadMaterial,
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Upload'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text('Error: $_error'))
          : _documents.isEmpty
          ? const Center(child: Text('No documents.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _documents.length,
                itemBuilder: (context, index) {
                  final doc = _documents[index];
                  final id = doc['id']! as int;
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.description_rounded),
                      title: Text(
                        doc['title'] as String? ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${doc['grade']}-${doc['section']} · '
                        '${doc['subject']} · ${doc['file_extension']}',
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.open_in_new_rounded),
                        onPressed: () => _openDocument(id),
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
