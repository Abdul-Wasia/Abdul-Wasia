import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'data_repository.dart';
import 'local_database.dart';
import 'screens/server_connect_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    required this.repository,
    required this.onSignedIn,
    super.key,
  });

  final DataRepository repository;
  final Future<void> Function(LocalUser user) onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _schoolCodeController = TextEditingController(text: 'DEMO');
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _passwordVisible = false;
  bool _busy = false;

  static final _demoAccounts =
      <({String code, String username, String role, String password})>[
        (
          code: 'DEMO',
          username: 'admin',
          role: 'School IT Admin',
          password: 'Demo123!',
        ),
        (
          code: 'DEMO',
          username: 'principal',
          role: 'Principal',
          password: 'Demo123!',
        ),
        (
          code: 'DEMO',
          username: 'gr_user',
          role: 'GR Office',
          password: 'Demo123!',
        ),
        (
          code: 'DEMO',
          username: 'fa_user',
          role: 'Faculty Advisor',
          password: 'Demo123!',
        ),
        (
          code: 'DEMO',
          username: 'teacher1',
          role: 'Teacher',
          password: 'Demo123!',
        ),
        (
          code: 'DEMO',
          username: 'student1',
          role: 'Student',
          password: 'Demo123!',
        ),
        (
          code: 'DEMO',
          username: 'finance_user',
          role: 'Finance',
          password: 'Demo123!',
        ),
        for (final grade in const ['6', '7', '8', '9', '10', '11', '12'])
          for (final (subject, suffix) in const [
            ('Mathematics', 'math'),
            ('Science', 'science'),
            ('English', 'english'),
            ('Urdu', 'urdu'),
          ])
            (
              code: 'DEMO',
              username: 'demo_teacher_g${grade}_$suffix',
              role: 'Grade $grade $subject Teacher',
              password: 'Demo123!',
            ),
      ];

  @override
  void dispose() {
    _schoolCodeController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final user = await widget.repository.login(
        schoolCode: _schoolCodeController.text,
        username: _usernameController.text,
        password: _passwordController.text,
      );
      if (!mounted) return;
      if (user == null) {
        _showMessage(
          'Sign in failed',
          'Check the school code, ID, and password.',
        );
        return;
      }
      await widget.onSignedIn(user);
    } catch (error) {
      if (mounted) {
        _showMessage('Unable to sign in', error.toString());
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String title, String message) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _showDemoAccounts() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: .78,
        minChildSize: .48,
        maxChildSize: .92,
        builder: (context, scrollController) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: SchoolColors.border,
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 12),
                child: Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Demo accounts',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Demo school password: Demo123!',
                            style: TextStyle(color: SchoolColors.muted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 24),
                  itemCount: _demoAccounts.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 7),
                  itemBuilder: (context, index) {
                    final account = _demoAccounts[index];
                    return ListTile(
                      tileColor: const Color(0xFFF8FAFC),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: SchoolColors.border),
                      ),
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xFFEFF6FF),
                        foregroundColor: SchoolColors.primary,
                        child: Icon(_roleIcon(account.role)),
                      ),
                      title: Text(
                        account.username,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('${account.code}  ·  ${account.role}'),
                      trailing: const Icon(
                        Icons.arrow_forward_rounded,
                        size: 19,
                      ),
                      onTap: () {
                        _schoolCodeController.text = account.code;
                        _usernameController.text = account.username;
                        _passwordController.text = account.password;
                        Navigator.pop(context);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showForgotPassword() async {
    final usernameCtrl = TextEditingController();
    final passwordCtrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset Demo Password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: usernameCtrl,
              decoration: const InputDecoration(labelText: 'SchoolSync ID'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passwordCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'New password (8+ characters)',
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
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) return;
    try {
      await widget.repository.resetForgottenPassword(
        schoolCode: 'DEMO',
        username: usernameCtrl.text,
        newPassword: passwordCtrl.text,
      );
      if (mounted) {
        _showMessage(
          'Password reset',
          'You can now sign in with the new password.',
        );
      }
    } catch (error) {
      if (mounted) _showMessage('Reset failed', error.toString());
    } finally {
      usernameCtrl.dispose();
      passwordCtrl.dispose();
    }
  }

  Future<void> _showAdmissionStatus() async {
    final referenceCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Admission Status'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: referenceCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Application reference',
                hintText: 'DEMO-AD-00001',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Guardian phone'),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () async {
                final result = await widget.repository.lookupAdmissionStatus(
                  reference: referenceCtrl.text,
                  guardianPhone: phoneCtrl.text,
                );
                if (!context.mounted) return;
                Navigator.pop(context);
                if (result == null) {
                  _showMessage(
                    'Application not found',
                    'Check the reference and guardian phone.',
                  );
                } else {
                  _showMessage(
                    'Admission status',
                    '${result['applicant_name']} · ${result['status']}'
                        '${result['review_note'] == null || (result['review_note'] as String).isEmpty ? '' : '\nNote: ${result['review_note']}'}',
                  );
                }
              },
              child: const Text('Check status'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    referenceCtrl.dispose();
    phoneCtrl.dispose();
  }

  IconData _roleIcon(String role) => switch (role) {
    'Platform Administrator' => Icons.admin_panel_settings_rounded,
    'School IT Admin' => Icons.admin_panel_settings_rounded,
    'IT Admin' => Icons.admin_panel_settings_rounded,
    'Principal' => Icons.school_rounded,
    'GR Office' => Icons.assignment_ind_rounded,
    'Faculty Advisor' => Icons.event_available_rounded,
    'Teacher' => Icons.co_present_rounded,
    'Student' => Icons.backpack_rounded,
    _ => Icons.account_balance_wallet_rounded,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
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
          ),
        ),
        const Positioned(top: -75, left: -65, child: _GlowCircle(size: 250)),
        const Positioned(
          bottom: -74,
          right: -56,
          child: _GlowCircle(size: 230),
        ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(25, 28, 25, 24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(25),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .22),
                        blurRadius: 38,
                        offset: const Offset(0, 20),
                      ),
                    ],
                  ),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: SchoolLogo(size: 58)),
                        const SizedBox(height: 14),
                        const Text(
                          'SchoolSync',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: SchoolColors.navy,
                            fontSize: 29,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.4,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Welcome back to your school',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: SchoolColors.muted,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 22),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const ServerConnectScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.wifi_rounded),
                          label: const Text('Connect to school web app'),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Use the same live records as the school website',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: SchoolColors.muted,
                          ),
                        ),
                        const SizedBox(height: 18),
                        _demoPanel(),
                        const SizedBox(height: 21),
                        Row(
                          children: [
                            Expanded(
                              child: TextButton.icon(
                                onPressed: _showForgotPassword,
                                icon: const Icon(Icons.lock_reset_rounded),
                                label: const Text('Forgot password'),
                              ),
                            ),
                            Expanded(
                              child: TextButton.icon(
                                onPressed: _showAdmissionStatus,
                                icon: const Icon(Icons.how_to_reg_rounded),
                                label: const Text('Admission status'),
                              ),
                            ),
                          ],
                        ),
                        TextFormField(
                          controller: _schoolCodeController,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'School code',
                            hintText: 'Demo school',
                            prefixIcon: Icon(Icons.apartment_rounded),
                          ),
                          validator: _required,
                        ),
                        const SizedBox(height: 13),
                        TextFormField(
                          controller: _usernameController,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.username],
                          decoration: const InputDecoration(
                            labelText: 'SchoolSync ID',
                            hintText: 'Enter your SchoolSync ID',
                            prefixIcon: Icon(Icons.person_outline_rounded),
                          ),
                          validator: _required,
                        ),
                        const SizedBox(height: 13),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: !_passwordVisible,
                          onFieldSubmitted: (_) => _signIn(),
                          autofillHints: const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: 'Password',
                            hintText: 'Enter your password',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(
                              tooltip: _passwordVisible
                                  ? 'Hide password'
                                  : 'Show password',
                              onPressed: () => setState(
                                () => _passwordVisible = !_passwordVisible,
                              ),
                              icon: Icon(
                                _passwordVisible
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                              ),
                            ),
                          ),
                          validator: _required,
                        ),
                        const SizedBox(height: 19),
                        FilledButton.icon(
                          onPressed: _busy ? null : _signIn,
                          icon: _busy
                              ? const SizedBox(
                                  width: 19,
                                  height: 19,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded),
                          label: Text(_busy ? 'Signing in…' : 'Sign in'),
                        ),
                        const SizedBox(height: 13),
                        const Text(
                          'Standalone offline app · Your data stays on this device',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: SchoolColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _demoPanel() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFEFF6FF),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0xFFBFDBFE)),
    ),
    child: Row(
      children: [
        Container(
          width: 39,
          height: 39,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.verified_user_rounded,
            color: SchoolColors.primary,
          ),
        ),
        const SizedBox(width: 11),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Try the demo',
                style: TextStyle(
                  color: SchoolColors.navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Choose from 7 roles in the Demo school',
                style: TextStyle(color: SchoolColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        TextButton(onPressed: _showDemoAccounts, child: const Text('Explore')),
      ],
    ),
  );

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'This field is required.' : null;
}

class _GlowCircle extends StatelessWidget {
  const _GlowCircle({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .055),
      shape: BoxShape.circle,
    ),
  );
}
