import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'data_repository.dart';
import 'local_database.dart';
import 'login_screen.dart';
import 'dashboard.dart';
import 'live_app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const demo = bool.fromEnvironment(
    'SCHOOLSYNC_DEMO_MODE',
    defaultValue: false,
  );
  runApp(demo ? const SchoolSyncApp() : const LiveSchoolSyncApp());
}

class SchoolSyncApp extends StatefulWidget {
  const SchoolSyncApp({super.key});

  @override
  State<SchoolSyncApp> createState() => _SchoolSyncAppState();
}

class _SchoolSyncAppState extends State<SchoolSyncApp> {
  DataRepository? _repository;
  LocalDatabase? _database;
  LocalUser? _user;
  Object? _startupError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    setState(() {
      _loading = true;
      _startupError = null;
    });
    try {
      final database = await LocalDatabase.open();
      final repository = DataRepository(database);
      if (!mounted) return;
      setState(() {
        _database = database;
        _repository = repository;
        _user = null;
        _startupError = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _startupError = error;
        _loading = false;
      });
    }
  }

  Future<void> _signIn(LocalUser user) async {
    if (!mounted) return;
    setState(() => _user = user);
  }

  Future<void> _signOut() async {
    if (!mounted) return;
    await _repository?.logout();
    setState(() => _user = null);
  }

  @override
  void dispose() {
    _database?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SchoolSync',
      debugShowCheckedModeBanner: false,
      theme: schoolTheme(),
      home: _loading
          ? const _StartupScreen()
          : _startupError != null
          ? _StartupError(error: _startupError!, onRetry: _initialize)
          : _database == null || _repository == null
          ? _StartupError(
              error: StateError('The app could not initialize.'),
              onRetry: _initialize,
            )
          : _user == null
          ? LoginScreen(repository: _repository!, onSignedIn: _signIn)
          : DashboardShell(
              key: ValueKey(_user!.id),
              repository: _repository!,
              database: _database!,
              user: _user!,
              onSignOut: _signOut,
              onUserChanged: (user) => setState(() => _user = user),
            ),
    );
  }
}

class _StartupScreen extends StatelessWidget {
  const _StartupScreen();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            SchoolColors.navy,
            SchoolColors.primary,
            SchoolColors.primaryDark,
          ],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SchoolLogo(size: 76),
            SizedBox(height: 18),
            Text(
              'SchoolSync',
              style: TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: .2,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'Preparing your school workspace',
              style: TextStyle(color: Colors.white70),
            ),
            SizedBox(height: 24),
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.storage_rounded,
              size: 52,
              color: SchoolColors.danger,
            ),
            const SizedBox(height: 16),
            const Text(
              'SchoolSync could not start.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              error.toString(),
              textAlign: TextAlign.center,
              style: const TextStyle(color: SchoolColors.muted),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    ),
  );
}
