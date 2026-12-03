import 'package:flutter/material.dart';

import 'api_service.dart';
import 'app_theme.dart';
import 'live_repository.dart';
import 'screens/live_workspace.dart';
import 'screens/applicant_screen.dart';

/// Session state owns the API client, never credentials or a local identity.
class LiveSession extends ChangeNotifier {
  LiveSession(this.api) : repository = LiveRepository(api) {
    api.onSessionExpired = expire;
  }
  final ApiService api;
  final LiveRepository repository;
  ApiUser? user;
  bool starting = true;
  String? startupMessage;
  bool _disposed = false;
  void _publish() {
    if (!_disposed) notifyListeners();
  }

  Future<void> restore() async {
    try {
      await api.restoreSession();
      if (api.sessionCookie != null) {
        final info = await api.userInfo();
        if (info['is_logged_in'] == true) {
          await repository
              .catalog(); // validates account/school/role server-side
          user = ApiUser.fromJson(info);
        } else {
          await api.clearSession();
        }
      }
    } catch (error) {
      startupMessage = error.toString();
    } finally {
      starting = false;
      _publish();
    }
  }

  Future<void> login(String code, String username, String password) async {
    repository.clearCache();
    await api.clearSession();
    final identity = await api.login(
      schoolCode: code.trim(),
      username: username.trim(),
      password: password,
    );
    user = identity;
    _publish();
  }

  Future<void> switchRole(String role) async {
    await api.switchRole(role);
    await refreshIdentity();
  }

  Future<void> refreshIdentity() async {
    repository.clearCache();
    final info = await api.userInfo();
    if (info['is_logged_in'] != true) {
      await api.clearSession();
      expire();
      throw ApiException('Session expired. Please sign in.', 401);
    }
    user = ApiUser.fromJson(info);
    _publish();
  }

  void expire() {
    user = null;
    repository.clearCache();
    _publish();
  }

  Future<void> logout() async {
    try {
      await api.logout();
    } finally {
      expire();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    api.invalidatePendingRequests();
    api.onSessionExpired = null;
    api.dispose();
    super.dispose();
  }
}

class LiveSchoolSyncApp extends StatefulWidget {
  const LiveSchoolSyncApp({super.key, this.api});
  final ApiService? api;
  @override
  State<LiveSchoolSyncApp> createState() => _LiveSchoolSyncAppState();
}

class _LiveSchoolSyncAppState extends State<LiveSchoolSyncApp> {
  late final LiveSession session;
  final navigator = GlobalKey<NavigatorState>();
  @override
  void initState() {
    super.initState();
    session = LiveSession(widget.api ?? ApiService());
    session.addListener(_changed);
    session.restore();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (session.user == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        navigator.currentState?.popUntil((route) => route.isFirst);
      });
    }
  }

  @override
  void dispose() {
    session.removeListener(_changed);
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'SchoolSync',
    navigatorKey: navigator,
    debugShowCheckedModeBanner: false,
    theme: schoolTheme(),
    darkTheme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: SchoolColors.primary,
        brightness: Brightness.dark,
      ),
      useMaterial3: true,
    ),
    home: session.starting
        ? const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SchoolLogo(size: 76),
                  SizedBox(height: 24),
                  CircularProgressIndicator(),
                ],
              ),
            ),
          )
        : session.user == null
        ? LiveLoginScreen(session: session)
        : LiveWorkspace(
            key: ValueKey(
              '${session.user!.id}:${session.user!.schoolId}:${session.user!.userType}',
            ),
            session: session,
          ),
  );
}

class LiveLoginScreen extends StatefulWidget {
  const LiveLoginScreen({super.key, required this.session});
  final LiveSession session;
  @override
  State<LiveLoginScreen> createState() => _LiveLoginScreenState();
}

class _LiveLoginScreenState extends State<LiveLoginScreen> {
  final form = GlobalKey<FormState>();
  final code = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();
  bool busy = false;
  bool visible = false;
  String? error;
  @override
  void dispose() {
    code.dispose();
    username.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.login(code.text, username.text, password.text);
      password.clear();
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(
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
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: SchoolLogo(size: 68)),
                        const SizedBox(height: 18),
                        Text(
                          'SchoolSync',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineLarge,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Your school, connected',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 24),
                        const Chip(
                          avatar: Icon(Icons.cloud_done_outlined),
                          label: Text('Live school workspace'),
                        ),
                        const SizedBox(height: 20),
                        if (widget.session.startupMessage != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(widget.session.startupMessage!),
                          ),
                        TextFormField(
                          controller: code,
                          enabled: !busy,
                          decoration: const InputDecoration(
                            labelText: 'School code',
                            prefixIcon: Icon(Icons.apartment),
                          ),
                          textCapitalization: TextCapitalization.characters,
                          validator: requiredText,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: username,
                          enabled: !busy,
                          autofillHints: const [AutofillHints.username],
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: requiredText,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: password,
                          enabled: !busy,
                          obscureText: !visible,
                          autofillHints: const [AutofillHints.password],
                          onFieldSubmitted: (_) {
                            if (!busy) login();
                          },
                          decoration: InputDecoration(
                            labelText: 'Password',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => visible = !visible),
                              icon: Icon(
                                visible
                                    ? Icons.visibility_off
                                    : Icons.visibility,
                              ),
                            ),
                          ),
                          validator: requiredText,
                        ),
                        const SizedBox(height: 18),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(
                              error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        FilledButton.icon(
                          onPressed: busy ? null : login,
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.login),
                          label: Text(busy ? 'Signing in…' : 'Sign in'),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => RecoveryScreen(
                                      api: widget.session.api,
                                      schoolCode: code.text,
                                    ),
                                  ),
                                ),
                          child: const Text('Forgot password?'),
                        ),
                        TextButton.icon(
                          onPressed: busy
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ApplicantScreen(
                                      api: widget.session.api,
                                      schoolCode: code.text,
                                    ),
                                  ),
                                ),
                          icon: const Icon(Icons.how_to_reg_outlined),
                          label: const Text('Apply / check admission status'),
                        ),
                        const Text(
                          'Uses the same records and permissions as your school website.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

String? requiredText(String? value) =>
    value == null || value.trim().isEmpty ? 'Required' : null;

class RecoveryScreen extends StatefulWidget {
  const RecoveryScreen({
    super.key,
    required this.api,
    required this.schoolCode,
  });
  final ApiService api;
  final String schoolCode;
  @override
  State<RecoveryScreen> createState() => _RecoveryScreenState();
}

class _RecoveryScreenState extends State<RecoveryScreen> {
  late final code = TextEditingController(text: widget.schoolCode);
  final email = TextEditingController();
  final otp = TextEditingController();
  final password = TextEditingController();
  final confirm = TextEditingController();
  final form = GlobalKey<FormState>();
  int step = 0;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    for (final c in [code, email, otp, password, confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> next() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (step == 0) {
        await widget.api.forgotPassword(
          schoolCode: code.text.trim(),
          email: email.text.trim(),
        );
      } else if (step == 1) {
        await widget.api.verifyOtp(otp.text.trim());
      } else {
        await widget.api.resetPassword(
          password: password.text,
          confirmPassword: confirm.text,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Password reset. Sign in with your new password.'),
          ),
        );
        Navigator.pop(context);
        return;
      }
      if (mounted) setState(() => step++);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Account recovery')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              [
                'Request a verification code',
                'Verify email OTP',
                'Set a new password',
              ][step],
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 24),
            Form(
              key: form,
              child: Column(
                children: [
                  if (step == 0) ...[
                    TextFormField(
                      controller: code,
                      decoration: const InputDecoration(
                        labelText: 'School code',
                      ),
                      validator: requiredText,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Account email',
                      ),
                      validator: requiredText,
                    ),
                  ],
                  if (step == 1)
                    TextFormField(
                      controller: otp,
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      decoration: const InputDecoration(
                        labelText: 'Six-digit OTP',
                      ),
                      validator: requiredText,
                    ),
                  if (step == 2) ...[
                    TextFormField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'New password',
                      ),
                      validator: (v) => v == null || v.length < 8
                          ? 'Use at least 8 characters'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: confirm,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Confirm password',
                      ),
                      validator: (v) =>
                          v != password.text ? 'Passwords do not match' : null,
                    ),
                  ],
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(error!),
              ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: busy ? null : next,
              child: Text(
                busy
                    ? 'Please wait…'
                    : ['Send OTP', 'Verify OTP', 'Reset password'][step],
              ),
            ),
            if (step == 1)
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        step = 0;
                        otp.clear();
                      }),
                child: const Text('Request another code'),
              ),
          ],
        ),
      ),
    ),
  );
}
