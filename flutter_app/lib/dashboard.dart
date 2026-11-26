import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';

import 'app_theme.dart';
import 'data_repository.dart';
import 'local_database.dart';
import 'screens/schools_screen.dart';
import 'screens/users_screen.dart';
import 'screens/grades_screen.dart';
import 'screens/sections_screen.dart';
import 'screens/subjects_screen.dart';
import 'screens/attendance_screen.dart';
import 'screens/student_attendance_screen.dart';
import 'screens/teacher_attendance_screen.dart';
import 'screens/timetable_screen.dart';
import 'screens/exam_schedule_screen.dart';
import 'screens/teacher_availability_screen.dart';
import 'screens/courses_screen.dart';
import 'screens/exam_results_screen.dart';
import 'screens/fees_screen.dart';
import 'screens/payroll_screen.dart';
import 'screens/assignments_screen.dart';
import 'screens/library_screen.dart';
import 'screens/announcements_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/admissions_screen.dart';
import 'screens/certificates_screen.dart';
import 'screens/documents_screen.dart';
import 'screens/report_cards_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/homework_screen.dart';
import 'screens/calendar_screen.dart';
import 'screens/leave_screen.dart';
import 'screens/previous_records_screen.dart';
import 'screens/id_card_screen.dart';
import 'screens/advanced_features_screen.dart';

class SchoolModule {
  const SchoolModule(
    this.title,
    this.type,
    this.icon,
    this.color,
    this.caption,
  );

  final String title;
  final String type;
  final IconData icon;
  final Color color;
  final String caption;
}

const _modulesByRole = <String, List<SchoolModule>>{
  'Platform_Admin': [
    SchoolModule(
      'Schools',
      'Schools',
      Icons.apartment_rounded,
      Color(0xFF0F766E),
      'Review active school accounts',
    ),
    SchoolModule(
      'School Accounts',
      'Accounts',
      Icons.manage_accounts_rounded,
      Color(0xFF7C3AED),
      'Manage school user accounts',
    ),
    SchoolModule(
      'Student Directory',
      'Students',
      Icons.groups_rounded,
      Color(0xFF0891B2),
      'Browse students by school',
    ),
    SchoolModule(
      'School Reports',
      'School Reports',
      Icons.insights_rounded,
      Color(0xFFD97706),
      'Platform overview',
    ),
  ],
  'IT_Admin': [
    SchoolModule(
      'Accounts',
      'Accounts',
      Icons.manage_accounts_rounded,
      Color(0xFF7C3AED),
      'Create role-based users',
    ),
    SchoolModule(
      'Grades & Classes',
      'Grades',
      Icons.class_rounded,
      Color(0xFF2563EB),
      'Grades, sections and subjects',
    ),
    SchoolModule(
      'Student Directory',
      'Students',
      Icons.groups_rounded,
      Color(0xFF0891B2),
      'Browse by school',
    ),
    SchoolModule(
      'School Reports',
      'School Reports',
      Icons.insights_rounded,
      Color(0xFFD97706),
      'Platform overview',
    ),
    SchoolModule(
      'Announcements',
      'Announcements',
      Icons.campaign_rounded,
      Color(0xFFDB2777),
      'Share school updates',
    ),
    SchoolModule(
      'Academic Calendar',
      'Calendar',
      Icons.calendar_month_rounded,
      Color(0xFF0F766E),
      'School dates and events',
    ),
    SchoolModule(
      'Academic Analytics',
      'Academic Analytics',
      Icons.analytics_rounded,
      Color(0xFF2563EB),
      'Class performance and pass rates',
    ),
    SchoolModule(
      'Board Results',
      'Board Results',
      Icons.fact_check_rounded,
      Color(0xFFD97706),
      'Board and final results',
    ),
    SchoolModule(
      'Attendance Register',
      'Attendance Register',
      Icons.grid_on_rounded,
      Color(0xFF16A34A),
      'Monthly class register',
    ),
    SchoolModule(
      'Conduct & Incidents',
      'Conduct',
      Icons.psychology_rounded,
      Color(0xFF7C3AED),
      'Commendations and conduct records',
    ),
    SchoolModule(
      'Parent Communication',
      'Parent Communication',
      Icons.chat_rounded,
      Color(0xFF0891B2),
      'Guardian contact history',
    ),
    SchoolModule(
      'Document Verification',
      'Document Verification',
      Icons.verified_user_rounded,
      Color(0xFF475569),
      'Verify submitted documents',
    ),
    SchoolModule(
      'Activity Log',
      'Activity Log',
      Icons.history_rounded,
      Color(0xFF475569),
      'Sensitive action audit trail',
    ),
  ],
  'Principal': [
    SchoolModule(
      'Students',
      'Students',
      Icons.groups_rounded,
      Color(0xFF0891B2),
      'Student directory',
    ),
    SchoolModule(
      'Grades & Classes',
      'Grades',
      Icons.class_rounded,
      Color(0xFF2563EB),
      'Manage grades and subjects',
    ),
    SchoolModule(
      'Accounts',
      'Accounts',
      Icons.manage_accounts_rounded,
      Color(0xFF7C3AED),
      'Manage school accounts',
    ),
    SchoolModule(
      'School Reports',
      'School Reports',
      Icons.insights_rounded,
      Color(0xFFD97706),
      'School-wide overview',
    ),
    SchoolModule(
      'Fee Defaulters',
      'Fee Defaulters',
      Icons.warning_amber_rounded,
      Color(0xFFDC2626),
      'Overdue fee records',
    ),
    SchoolModule(
      'Attendance',
      'Attendance',
      Icons.fact_check_rounded,
      Color(0xFF16A34A),
      'Daily school register',
    ),
    SchoolModule(
      'Results & Grades',
      'Results',
      Icons.query_stats_rounded,
      Color(0xFF2563EB),
      'Exams and report results',
    ),
    SchoolModule(
      'Fees',
      'Fees',
      Icons.account_balance_wallet_rounded,
      Color(0xFFD97706),
      'Fee collection overview',
    ),
    SchoolModule(
      'Timetable',
      'Timetable',
      Icons.calendar_view_week_rounded,
      Color(0xFF7C3AED),
      'School schedule',
    ),
    SchoolModule(
      'Courses & Subjects',
      'Courses',
      Icons.menu_book_rounded,
      Color(0xFF0891B2),
      'Classes and learning',
    ),
    SchoolModule(
      'Assignments',
      'Assignments',
      Icons.assignment_rounded,
      Color(0xFFDB2777),
      'Assigned classwork',
    ),
    SchoolModule(
      'Leave Requests',
      'Leave',
      Icons.event_note_rounded,
      Color(0xFF0F766E),
      'Review pending leave',
    ),
    SchoolModule(
      'Announcements',
      'Announcements',
      Icons.campaign_rounded,
      Color(0xFFDB2777),
      'School notice board',
    ),
    SchoolModule(
      'Documents',
      'Documents',
      Icons.folder_copy_rounded,
      Color(0xFF475569),
      'Local document records',
    ),
    SchoolModule(
      'Certificates',
      'Certificates',
      Icons.verified_rounded,
      Color(0xFF2563EB),
      'Student certificates',
    ),
    SchoolModule(
      'Notifications',
      'Notifications',
      Icons.notifications_active_rounded,
      Color(0xFFEA580C),
      'School notifications',
    ),
    SchoolModule(
      'Academic Calendar',
      'Calendar',
      Icons.calendar_month_rounded,
      Color(0xFF0F766E),
      'School dates and events',
    ),
    SchoolModule(
      'Payroll',
      'Payroll',
      Icons.payments_rounded,
      Color(0xFF059669),
      'Teacher payroll records',
    ),
    SchoolModule(
      'Academic Analytics',
      'Academic Analytics',
      Icons.analytics_rounded,
      Color(0xFF2563EB),
      'Class performance',
    ),
    SchoolModule(
      'Board Results',
      'Board Results',
      Icons.fact_check_rounded,
      Color(0xFFD97706),
      'Board result batches',
    ),
    SchoolModule(
      'Conduct & Incidents',
      'Conduct',
      Icons.psychology_rounded,
      Color(0xFF7C3AED),
      'Student conduct records',
    ),
    SchoolModule(
      'Parent Communication',
      'Parent Communication',
      Icons.chat_rounded,
      Color(0xFF0891B2),
      'Guardian communication',
    ),
    SchoolModule(
      'Activity Log',
      'Activity Log',
      Icons.history_rounded,
      Color(0xFF475569),
      'Audit activity',
    ),
  ],
  'GR_Office': [
    SchoolModule(
      'Students',
      'Students',
      Icons.groups_rounded,
      Color(0xFF0891B2),
      'Registration and profiles',
    ),
    SchoolModule(
      'Admissions',
      'Admissions',
      Icons.how_to_reg_rounded,
      Color(0xFF7C3AED),
      'Admission applications',
    ),
    SchoolModule(
      'Student Documents',
      'Documents',
      Icons.folder_copy_rounded,
      Color(0xFF475569),
      'Document register',
    ),
    SchoolModule(
      'Certificates',
      'Certificates',
      Icons.verified_rounded,
      Color(0xFF2563EB),
      'Student certificates',
    ),
    SchoolModule(
      'Accounts',
      'Accounts',
      Icons.manage_accounts_rounded,
      Color(0xFF2563EB),
      'Create student accounts',
    ),
    SchoolModule(
      'Notifications',
      'Notifications',
      Icons.notifications_active_rounded,
      Color(0xFFEA580C),
      'Office notifications',
    ),
    SchoolModule(
      'Document Verification',
      'Document Verification',
      Icons.verified_user_rounded,
      Color(0xFF475569),
      'Document verification',
    ),
    SchoolModule(
      'Student Conduct',
      'Conduct',
      Icons.psychology_rounded,
      Color(0xFF7C3AED),
      'Student conduct history',
    ),
  ],
  'FA': [
    SchoolModule(
      'Students',
      'Students',
      Icons.groups_rounded,
      Color(0xFF0891B2),
      'School student directory',
    ),
    SchoolModule(
      'Attendance',
      'Attendance',
      Icons.fact_check_rounded,
      Color(0xFF16A34A),
      'Review attendance',
    ),
    SchoolModule(
      'Teacher Attendance',
      'Teacher Attendance',
      Icons.co_present_rounded,
      Color(0xFF0F766E),
      'Daily teacher register',
    ),
    SchoolModule(
      'Courses & Subjects',
      'Courses',
      Icons.menu_book_rounded,
      Color(0xFF0891B2),
      'Teacher course assignments',
    ),
    SchoolModule(
      'Timetable',
      'Timetable',
      Icons.calendar_view_week_rounded,
      Color(0xFF7C3AED),
      'Periods and schedules',
    ),
    SchoolModule(
      'Teacher Availability',
      'Teacher Availability',
      Icons.schedule_rounded,
      Color(0xFF2563EB),
      'Review teacher availability',
    ),
    SchoolModule(
      'Exam Schedule',
      'Exam Schedule',
      Icons.edit_calendar_rounded,
      Color(0xFFD97706),
      'Exam dates and rooms',
    ),
    SchoolModule(
      'Results & Grades',
      'Results',
      Icons.query_stats_rounded,
      Color(0xFF2563EB),
      'Results overview',
    ),
    SchoolModule(
      'Leave Requests',
      'Leave',
      Icons.event_note_rounded,
      Color(0xFFDB2777),
      'Review requests',
    ),
    SchoolModule(
      'Announcements',
      'Announcements',
      Icons.campaign_rounded,
      Color(0xFFDB2777),
      'School notice board',
    ),
    SchoolModule(
      'Notifications',
      'Notifications',
      Icons.notifications_active_rounded,
      Color(0xFFEA580C),
      'School notifications',
    ),
    SchoolModule(
      'Library',
      'Library',
      Icons.local_library_rounded,
      Color(0xFF475569),
      'School library records',
    ),
    SchoolModule(
      'Academic Analytics',
      'Academic Analytics',
      Icons.analytics_rounded,
      Color(0xFF2563EB),
      'Class performance',
    ),
    SchoolModule(
      'Board Results',
      'Board Results',
      Icons.fact_check_rounded,
      Color(0xFFD97706),
      'Board result batches',
    ),
    SchoolModule(
      'Attendance Register',
      'Attendance Register',
      Icons.grid_on_rounded,
      Color(0xFF16A34A),
      'Monthly attendance register',
    ),
    SchoolModule(
      'Parent Communication',
      'Parent Communication',
      Icons.chat_rounded,
      Color(0xFF0891B2),
      'Guardian communication',
    ),
  ],
  'Teacher': [
    SchoolModule(
      'AI Study Assistant',
      'AI Assistant',
      Icons.auto_awesome_rounded,
      Color(0xFF7C3AED),
      'Offline quiz, summarizer and planner',
    ),
    SchoolModule(
      'My Courses',
      'Courses',
      Icons.menu_book_rounded,
      Color(0xFF0891B2),
      'Assigned classes and subjects',
    ),
    SchoolModule(
      'Daily Attendance',
      'Attendance',
      Icons.fact_check_rounded,
      Color(0xFF16A34A),
      'Record class attendance',
    ),
    SchoolModule(
      'Results & Grades',
      'Results',
      Icons.query_stats_rounded,
      Color(0xFF2563EB),
      'Enter examination results',
    ),
    SchoolModule(
      'Timetable',
      'Timetable',
      Icons.calendar_view_week_rounded,
      Color(0xFF7C3AED),
      'Teaching schedule',
    ),
    SchoolModule(
      'Assignments',
      'Assignments',
      Icons.assignment_rounded,
      Color(0xFFDB2777),
      'Create and review assignments',
    ),
    SchoolModule(
      'Homework',
      'Homework',
      Icons.edit_note_rounded,
      Color(0xFFD97706),
      'Class homework',
    ),
    SchoolModule(
      'Course Materials',
      'Documents',
      Icons.folder_copy_rounded,
      Color(0xFF475569),
      'Upload notes and study files',
    ),
    SchoolModule(
      'My Availability',
      'Teacher Availability',
      Icons.schedule_rounded,
      Color(0xFF0F766E),
      'Set teaching availability',
    ),
    SchoolModule(
      'My Leave',
      'Leave',
      Icons.event_note_rounded,
      Color(0xFFDB2777),
      'Submit and track leave',
    ),
    SchoolModule(
      'My Salary Slip',
      'Salary Slip',
      Icons.receipt_long_rounded,
      Color(0xFF059669),
      'Payroll slip and deductions',
    ),
    SchoolModule(
      'Announcements',
      'Announcements',
      Icons.campaign_rounded,
      Color(0xFFDB2777),
      'School notice board',
    ),
    SchoolModule(
      'Notifications',
      'Notifications',
      Icons.notifications_active_rounded,
      Color(0xFFEA580C),
      'Your updates',
    ),
    SchoolModule(
      'Library',
      'Library',
      Icons.local_library_rounded,
      Color(0xFF475569),
      'School library records',
    ),
    SchoolModule(
      'Conduct & Incidents',
      'Conduct',
      Icons.psychology_rounded,
      Color(0xFF7C3AED),
      'Record student conduct',
    ),
    SchoolModule(
      'Parent Communication',
      'Parent Communication',
      Icons.chat_rounded,
      Color(0xFF0891B2),
      'Guardian contact history',
    ),
  ],
  'Student': [
    SchoolModule(
      'Student ID Card',
      'ID Card',
      Icons.badge_rounded,
      Color(0xFF2563EB),
      'Your school identity card',
    ),
    SchoolModule(
      'AI Study Assistant',
      'AI Assistant',
      Icons.auto_awesome_rounded,
      Color(0xFF7C3AED),
      'Offline chat, quiz and study planner',
    ),
    SchoolModule(
      'My Medical Profile',
      'Medical Profile',
      Icons.medical_services_rounded,
      Color(0xFFDC2626),
      'Emergency and medical details',
    ),
    SchoolModule(
      'My Courses',
      'Courses',
      Icons.menu_book_rounded,
      Color(0xFF0891B2),
      'Your classes and subjects',
    ),
    SchoolModule(
      'Attendance',
      'Attendance',
      Icons.fact_check_rounded,
      Color(0xFF16A34A),
      'Your attendance record',
    ),
    SchoolModule(
      'Assignments',
      'Assignments',
      Icons.assignment_rounded,
      Color(0xFFDB2777),
      'Your assigned work',
    ),
    SchoolModule(
      'Results',
      'Results',
      Icons.query_stats_rounded,
      Color(0xFF2563EB),
      'Exams and grades',
    ),
    SchoolModule(
      'Timetable',
      'Timetable',
      Icons.calendar_view_week_rounded,
      Color(0xFF7C3AED),
      'Your weekly schedule',
    ),
    SchoolModule(
      'Homework',
      'Homework',
      Icons.edit_note_rounded,
      Color(0xFFD97706),
      'Class homework',
    ),
    SchoolModule(
      'Fees',
      'Fees',
      Icons.account_balance_wallet_rounded,
      Color(0xFF059669),
      'Fee status',
    ),
    SchoolModule(
      'Fee Challan',
      'Fee Challan',
      Icons.receipt_rounded,
      Color(0xFFD97706),
      'Printable fee challan',
    ),
    SchoolModule(
      'Leave',
      'Leave',
      Icons.event_note_rounded,
      Color(0xFFDB2777),
      'Submit a leave request',
    ),
    SchoolModule(
      'Exam Schedule',
      'Exam Schedule',
      Icons.edit_calendar_rounded,
      Color(0xFFD97706),
      'Upcoming examinations',
    ),
    SchoolModule(
      'Announcements',
      'Announcements',
      Icons.campaign_rounded,
      Color(0xFFDB2777),
      'School notice board',
    ),
    SchoolModule(
      'Documents',
      'Documents',
      Icons.folder_copy_rounded,
      Color(0xFF475569),
      'Your documents',
    ),
    SchoolModule(
      'Notifications',
      'Notifications',
      Icons.notifications_active_rounded,
      Color(0xFFEA580C),
      'Your updates',
    ),
    SchoolModule(
      'Library',
      'Library',
      Icons.local_library_rounded,
      Color(0xFF475569),
      'School library records',
    ),
    SchoolModule(
      'Previous Records',
      'Previous Records',
      Icons.folder_rounded,
      Color(0xFF7C3AED),
      'Past academic records',
    ),
    SchoolModule(
      'Board Results',
      'Board Results',
      Icons.fact_check_rounded,
      Color(0xFFD97706),
      'Published board results',
    ),
    SchoolModule(
      'Conduct & Incidents',
      'Conduct',
      Icons.psychology_rounded,
      Color(0xFF7C3AED),
      'Your conduct history',
    ),
  ],
  'Finance': [
    SchoolModule(
      'Student Fees',
      'Fees',
      Icons.account_balance_wallet_rounded,
      Color(0xFF059669),
      'Payments and fee status',
    ),
    SchoolModule(
      'Fee Defaulters',
      'Fee Defaulters',
      Icons.warning_amber_rounded,
      Color(0xFFDC2626),
      'Overdue fees and reminders',
    ),
    SchoolModule(
      'Teacher Payroll',
      'Payroll',
      Icons.payments_rounded,
      Color(0xFFD97706),
      'Payroll records',
    ),
    SchoolModule(
      'Teacher Leave',
      'Leave',
      Icons.event_note_rounded,
      Color(0xFFDB2777),
      'Teacher leave requests',
    ),
    SchoolModule(
      'Documents',
      'Documents',
      Icons.folder_copy_rounded,
      Color(0xFF475569),
      'Your documents',
    ),
    SchoolModule(
      'Report Cards',
      'Report Cards',
      Icons.assignment_rounded,
      Color(0xFF2563EB),
      'Your exam report card',
    ),
    SchoolModule(
      'Notifications',
      'Notifications',
      Icons.notifications_active_rounded,
      Color(0xFFEA580C),
      'Your updates',
    ),
    SchoolModule(
      'Parent Communication',
      'Parent Communication',
      Icons.chat_rounded,
      Color(0xFF0891B2),
      'Fee and guardian communication',
    ),
  ],
};

String roleLabel(String role) => switch (role) {
  'IT_Admin' => 'IT Admin',
  'GR_Office' => 'GR Office',
  'FA' => 'Faculty Advisor',
  _ => role,
};

class DashboardShell extends StatefulWidget {
  const DashboardShell({
    required this.repository,
    required this.database,
    required this.user,
    required this.onSignOut,
    required this.onUserChanged,
    super.key,
  });

  final DataRepository repository;
  final LocalDatabase database;
  final LocalUser user;
  final Future<void> Function() onSignOut;
  final ValueChanged<LocalUser> onUserChanged;

  @override
  State<DashboardShell> createState() => _DashboardShellState();
}

class _DashboardShellState extends State<DashboardShell> {
  int _tab = 0;
  bool _loadingSchools = false;
  List<Map<String, Object?>> _schools = const [];

  @override
  void initState() {
    super.initState();
    _loadSchools();
  }

  List<SchoolModule> get _modules =>
      _modulesByRole[widget.user.role] ?? const <SchoolModule>[];

  Future<void> _loadSchools() async {
    if (!widget.user.isPlatformAdmin) return;
    setState(() => _loadingSchools = true);
    try {
      _schools = await widget.database.schoolsFor(widget.user);
    } finally {
      if (mounted) setState(() => _loadingSchools = false);
    }
  }

  Future<void> _switchSchool(Map<String, Object?> school) async {
    final currentId = widget.user.schoolId;
    final newId = school['id'] as int?;
    if (newId == null || newId == currentId) return;

    final code = school['code'] as String?;
    if (code == null || code.isEmpty) return;

    final entered = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Switch to ${school['name']}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('School code: $code'),
            const SizedBox(height: 16),
            TextField(
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                hintText: 'Enter your password',
              ),
              onChanged: (v) => Navigator.of(context).pop(v),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (entered == null || entered.isEmpty) return;

    try {
      final switched = await widget.database.authenticate(
        schoolCode: code,
        username: widget.user.username,
        password: entered,
      );
      if (switched == null) {
        if (mounted) _showSnack(context, 'Switch failed. Check your password.');
        return;
      }
      if (mounted) {
        widget.onUserChanged(switched);
        setState(() {
          _schools = const [];
        });
        _showSnack(context, 'Switched to ${school['name']}.');
      }
    } catch (error) {
      _showError(context, error);
    }
  }

  Widget _buildSchoolSwitcher() {
    if (!widget.user.isPlatformAdmin) return const SizedBox.shrink();
    return PopupMenuButton<Map<String, Object?>>(
      tooltip: 'Switch school',
      onSelected: _switchSchool,
      itemBuilder: (context) => _schools
          .map(
            (s) => PopupMenuItem(
              value: s,
              child: Row(
                children: [
                  Icon(
                    s['id'] == widget.user.schoolId
                        ? Icons.check_circle_rounded
                        : Icons.school_rounded,
                    color: s['id'] == widget.user.schoolId
                        ? Colors.green
                        : null,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${s['name']} (${s['code']})',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: s['id'] == widget.user.schoolId
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.school_rounded, size: 20),
            const SizedBox(width: 4),
            if (_loadingSchools)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Text(
                widget.user.schoolName,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
          ],
        ),
      ),
    );
  }

  void _openModule(SchoolModule module) {
    Widget page;
    switch (module.type) {
      case 'Schools':
        page = SchoolsScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Grades':
        page = GradesScreen(repository: widget.repository, user: widget.user);
        break;
      case 'AI Assistant':
        page = AIAssistantScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Medical Profile':
        page = MedicalProfileScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'School Reports':
        page = SchoolReportsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Fee Defaulters':
        page = FeeDefaultersScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Fee Challan':
        page = FeesScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Salary Slip':
        page = PayrollScreen(repository: widget.repository, user: widget.user);
        break;
      case 'ID Card':
        page = IDCardScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Conduct':
        page = ConductScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Board Results':
        page = BoardResultsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Parent Communication':
        page = ParentCommunicationScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Document Verification':
        page = DocumentVerificationScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Activity Log':
        page = ActivityLogScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Academic Analytics':
        page = AcademicAnalyticsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Attendance Register':
        page = AttendanceRegisterScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Accounts':
        page = UsersScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Sections':
        page = SectionsScreen(
          repository: widget.repository,
          user: widget.user,
          gradeName: 'All Grades',
        );
        break;
      case 'Subjects':
        page = SubjectsScreen(
          repository: widget.repository,
          user: widget.user,
          gradeName: 'All Grades',
        );
        break;
      case 'Students':
        page = StudentsPage(database: widget.database, user: widget.user);
        break;
      case 'Attendance':
        page = widget.user.role == 'Student'
            ? StudentAttendanceScreen(
                repository: widget.repository,
                user: widget.user,
              )
            : AttendanceScreen(
                repository: widget.repository,
                user: widget.user,
              );
        break;
      case 'Teacher Attendance':
        page = TeacherAttendanceScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Documents':
        page = DocumentsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Certificates':
        page = CertificatesScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Report Cards':
        page = ReportCardsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Results':
        page = ExamResultsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Exam Schedule':
        page = ExamScheduleScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Fees':
        page = FeesScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Payroll':
        page = PayrollScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Library':
        page = LibraryScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Announcements':
        page = AnnouncementsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Admissions':
        page = AdmissionsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Notifications':
        page = NotificationsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Courses':
        page = CoursesScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Timetable':
        page = TimetableScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Homework':
        page = HomeworkScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Assignments':
        page = AssignmentsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Leave':
        page = LeaveScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Teacher Availability':
        page = TeacherAvailabilityScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      case 'Calendar':
        page = CalendarScreen(repository: widget.repository, user: widget.user);
        break;
      case 'Previous Records':
        page = PreviousRecordsScreen(
          repository: widget.repository,
          user: widget.user,
        );
        break;
      default:
        page = RecordsPage(
          database: widget.database,
          user: widget.user,
          module: module,
        );
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (context) => page));
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['Dashboard', 'School modules', 'My profile'];
    final pages = [
      DashboardPage(
        database: widget.database,
        user: widget.user,
        modules: _modules,
        onOpenModule: _openModule,
      ),
      ModuleCatalog(modules: _modules, onOpenModule: _openModule),
      ProfileScreen(
        repository: widget.repository,
        user: widget.user,
        onUserChanged: widget.onUserChanged,
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 17,
        title: Row(
          children: [
            const SchoolLogo(size: 34),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titles[_tab],
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  widget.user.schoolName,
                  style: const TextStyle(
                    fontSize: 11,
                    color: SchoolColors.muted,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => _openModule(
              _modules.firstWhere(
                (module) => module.type == 'Notifications',
                orElse: () => const SchoolModule(
                  'Notifications',
                  'Notifications',
                  Icons.notifications_active_rounded,
                  Color(0xFFEA580C),
                  'Your updates',
                ),
              ),
            ),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          _buildSchoolSwitcher(),
          PopupMenuButton<String>(
            tooltip: 'Account menu',
            onSelected: (value) {
              if (value == 'profile') setState(() => _tab = 2);
              if (value == 'logout') widget.onSignOut();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'profile',
                child: Text('Profile & password'),
              ),
              PopupMenuItem(value: 'logout', child: Text('Sign out')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: CircleAvatar(
                radius: 17,
                backgroundColor: const Color(0xFFEFF6FF),
                foregroundColor: SchoolColors.primary,
                child: Text(
                  widget.user.name.isEmpty
                      ? 'U'
                      : widget.user.name[0].toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ),
        ],
      ),
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_rounded),
            selectedIcon: Icon(Icons.apps_rounded),
            label: 'Modules',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({
    required this.database,
    required this.user,
    required this.modules,
    required this.onOpenModule,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;
  final List<SchoolModule> modules;
  final ValueChanged<SchoolModule> onOpenModule;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 8, 18, 26),
    children: [
      _WelcomeBanner(user: user),
      const SizedBox(height: 20),
      Row(
        children: [
          const Expanded(
            child: Text(
              'School at a glance',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            'OFFLINE DEMO',
            style: TextStyle(
              color: SchoolColors.primary,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
        ],
      ),
      const SizedBox(height: 11),
      FutureBuilder<Map<String, int>>(
        future: database.dashboardStats(user),
        builder: (context, snapshot) {
          if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
          if (!snapshot.hasData) return const _StatsLoading();
          return _StatsGrid(stats: snapshot.data!, role: user.role);
        },
      ),
      const SizedBox(height: 22),
      const Text(
        'Quick actions',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 11),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth > 700 ? 4 : 2;
          final width = (constraints.maxWidth - ((columns - 1) * 11)) / columns;
          return Wrap(
            spacing: 11,
            runSpacing: 11,
            children: [
              for (final module in modules.take(6))
                SizedBox(
                  width: width,
                  child: _QuickActionCard(
                    module: module,
                    onTap: () => onOpenModule(module),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 22),
      _LatestNotice(database: database, user: user),
    ],
  );
}

class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner({required this.user});

  final LocalUser user;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [SchoolColors.navy, SchoolColors.primary, Color(0xFF4F46E5)],
      ),
      boxShadow: [
        BoxShadow(
          color: SchoolColors.primary.withValues(alpha: .19),
          blurRadius: 22,
          offset: const Offset(0, 10),
        ),
      ],
    ),
    child: Stack(
      children: [
        Positioned(
          right: -9,
          top: -13,
          child: Icon(
            Icons.school_rounded,
            size: 108,
            color: Colors.white.withValues(alpha: .09),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Text(
                roleLabel(user.role),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 15),
            Text(
              'Welcome, ${user.name.split(' ').first}!',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              user.isPlatformAdmin
                  ? 'Manage every school on this device.'
                  : 'Here is what is happening at ${user.schoolName}.',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 15),
            Row(
              children: [
                const Icon(
                  Icons.wifi_off_rounded,
                  size: 15,
                  color: Colors.white70,
                ),
                const SizedBox(width: 6),
                Text(
                  'Private on-device workspace  ·  ${user.schoolCode}',
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.stats, required this.role});

  final Map<String, int> stats;
  final String role;

  @override
  Widget build(BuildContext context) {
    final keys = switch (role) {
      'IT_Admin' => ['Schools', 'Student', 'Teacher', 'Principal'],
      'Student' => ['Attendance', 'Results', 'Assignments', 'Fees'],
      'Teacher' => ['Attendance', 'Assignments', 'Results', 'Leave'],
      'Finance' => ['Fees', 'Payroll', 'Leave', 'Student'],
      'GR_Office' => ['Student', 'Admissions', 'Documents', 'Notifications'],
      'FA' => ['Student', 'Teacher Attendance', 'Leave', 'Results'],
      _ => ['Student', 'Teacher', 'Attendance', 'Leave'],
    };
    final colors = [
      SchoolColors.primary,
      SchoolColors.success,
      SchoolColors.warning,
      const Color(0xFF7C3AED),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 700 ? 4 : 2;
        final width = (constraints.maxWidth - ((columns - 1) * 10)) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var index = 0; index < keys.length; index++)
              SizedBox(
                width: width,
                child: _StatCard(
                  title: keys[index],
                  value: stats[keys[index]] ?? 0,
                  color: colors[index % colors.length],
                  icon: _moduleIcon(keys[index]),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String title;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .11),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: SchoolColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({required this.module, required this.onTap});

  final SchoolModule module;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: module.color.withValues(alpha: .11),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(module.icon, color: module.color, size: 21),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                module.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: SchoolColors.muted,
              size: 19,
            ),
          ],
        ),
      ),
    ),
  );
}

class _LatestNotice extends StatelessWidget {
  const _LatestNotice({required this.database, required this.user});

  final LocalDatabase database;
  final LocalUser user;

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, Object?>>>(
        future: database.recordsFor(user, 'Announcements'),
        builder: (context, snapshot) {
          if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
          final records = snapshot.data ?? const <Map<String, Object?>>[];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.campaign_rounded, color: SchoolColors.primary),
                      SizedBox(width: 9),
                      Text(
                        'Latest announcements',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (records.isEmpty)
                    const _EmptyState(
                      icon: Icons.mark_email_read_outlined,
                      title: 'No announcements yet',
                      subtitle: 'School updates will appear here.',
                    )
                  else
                    ...records
                        .take(3)
                        .map((record) => _AnnouncementTile(record: record)),
                ],
              ),
            ),
          );
        },
      );
}

class _AnnouncementTile extends StatelessWidget {
  const _AnnouncementTile({required this.record});

  final Map<String, Object?> record;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          record['title'] as String? ?? '',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if ((record['details'] as String? ?? '').isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            record['details'] as String? ?? '',
            style: const TextStyle(color: SchoolColors.muted, fontSize: 13),
          ),
        ],
      ],
    ),
  );
}

class ModuleCatalog extends StatelessWidget {
  const ModuleCatalog({
    required this.modules,
    required this.onOpenModule,
    super.key,
  });

  final List<SchoolModule> modules;
  final ValueChanged<SchoolModule> onOpenModule;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
    children: [
      const Text(
        'Your SchoolSync workspace',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 5),
      const Text(
        'Choose a module to view or manage your permitted school data.',
        style: TextStyle(color: SchoolColors.muted, fontSize: 13),
      ),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth > 700 ? 3 : 2;
          final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
          return Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final module in modules)
                SizedBox(
                  width: width,
                  child: _ModuleCard(
                    module: module,
                    onTap: () => onOpenModule(module),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({required this.module, required this.onTap});

  final SchoolModule module;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: module.color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(module.icon, color: module.color, size: 24),
            ),
            const SizedBox(height: 14),
            Text(
              module.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            const SizedBox(height: 5),
            Text(
              module.caption,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: SchoolColors.muted, fontSize: 11),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  'Open module',
                  style: TextStyle(
                    color: module.color,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: module.color,
                  size: 16,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class SchoolsPage extends StatefulWidget {
  const SchoolsPage({required this.database, required this.user, super.key});

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<SchoolsPage> createState() => _SchoolsPageState();
}

class _SchoolsPageState extends State<SchoolsPage> {
  late Future<List<Map<String, Object?>>> _schools;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() => _schools = widget.database.schoolsFor(widget.user);

  Future<void> _editSchool([Map<String, Object?>? school]) async {
    final result = await showModalBottomSheet<_SchoolInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _SchoolForm(school: school),
    );
    if (result == null || !mounted) return;
    try {
      if (school == null) {
        await widget.database.createSchool(
          widget.user,
          name: result.name,
          code: result.code,
          address: result.address,
        );
      } else {
        await widget.database.updateSchool(
          widget.user,
          schoolId: school['id']! as int,
          name: result.name,
          code: result.code,
          address: result.address,
        );
      }
      setState(_refresh);
    } catch (error) {
      _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Demo school')),
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: _schools,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final schools = snapshot.data!;
        if (schools.isEmpty) {
          return const _EmptyState(
            icon: Icons.apartment_rounded,
            title: 'No schools on this device',
            subtitle: 'Create a school to begin the offline demonstration.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 94),
          itemCount: schools.length,
          separatorBuilder: (context, index) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final school = schools[index];
            return Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                leading: const _IconBubble(
                  icon: Icons.apartment_rounded,
                  color: SchoolColors.primary,
                ),
                title: Text(
                  school['name'] as String,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${school['code']}  ·  ${school['address']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton(
                  tooltip: 'Edit school',
                  onPressed: () => _editSchool(school),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _SchoolInput {
  const _SchoolInput(this.name, this.code, this.address);

  final String name;
  final String code;
  final String address;
}

class _SchoolForm extends StatefulWidget {
  const _SchoolForm({this.school});

  final Map<String, Object?>? school;

  @override
  State<_SchoolForm> createState() => _SchoolFormState();
}

class _SchoolFormState extends State<_SchoolForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(
    text: widget.school?['name'] as String?,
  );
  late final _code = TextEditingController(
    text: widget.school?['code'] as String?,
  );
  late final _address = TextEditingController(
    text: widget.school?['address'] as String?,
  );

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _BottomSheetFrame(
    title: widget.school == null ? 'Create a school' : 'Edit school',
    subtitle: 'School records stay separate on this device.',
    child: Form(
      key: _formKey,
      child: Column(
        children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'School name'),
            validator: _required,
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Unique school code'),
            validator: _required,
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _address,
            decoration: const InputDecoration(labelText: 'Address / notes'),
            maxLines: 2,
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.pop(
                context,
                _SchoolInput(_name.text, _code.text, _address.text),
              );
            },
            child: Text(
              widget.school == null ? 'Create school' : 'Save changes',
            ),
          ),
        ],
      ),
    ),
  );
}

class AccountsPage extends StatefulWidget {
  const AccountsPage({required this.database, required this.user, super.key});

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  String? _selectedCode;
  late Future<List<Map<String, Object?>>> _schools;
  Future<List<Map<String, Object?>>>? _users;

  @override
  void initState() {
    super.initState();
    _schools = widget.database.schoolsFor(widget.user);
    if (!widget.user.isPlatformAdmin) {
      _users = widget.database.usersFor(widget.user);
    } else {
      _selectedCode = 'DEMO';
      _users = Future.value(const <Map<String, Object?>>[]);
      _loadUsers();
    }
  }

  Future<int?> _selectedSchoolId() async {
    final schools = await _schools;
    for (final school in schools) {
      if (school['code'] == _selectedCode) return school['id']! as int;
    }
    return null;
  }

  Future<void> _loadUsers() async {
    if (!widget.user.isPlatformAdmin) {
      setState(() => _users = widget.database.usersFor(widget.user));
      return;
    }
    final schoolId = await _selectedSchoolId();
    if (!mounted) return;
    setState(() {
      _users = widget.database.usersFor(widget.user, schoolId: schoolId);
    });
  }

  Future<void> _createAccount() async {
    final schools = await _schools;
    if (!mounted) return;
    final result = await showModalBottomSheet<_AccountInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _AccountForm(
        actor: widget.user,
        schools: schools,
        defaultSchoolCode: widget.user.isPlatformAdmin
            ? _selectedCode ?? 'DEMO'
            : widget.user.schoolCode,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await widget.database.createAccount(
        widget.user,
        username: result.username,
        name: result.name,
        role: result.role,
        password: result.password,
        schoolCode: result.schoolCode,
        grade: result.grade,
        section: result.section,
        rollNumber: result.rollNumber,
        subjects: result.subjects,
      );
      await _loadUsers();
      if (mounted) _showSnack(context, 'Account created on this device.');
    } catch (error) {
      _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('School accounts')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _createAccount,
      icon: const Icon(Icons.person_add_alt_1_rounded),
      label: const Text('Create account'),
    ),
    body: Column(
      children: [
        if (widget.user.isPlatformAdmin)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: _schools,
              builder: (context, snapshot) {
                if (!snapshot.hasData || snapshot.data!.isEmpty) {
                  return const SizedBox.shrink();
                }
                final codes = snapshot.data!
                    .map((school) => school['code']! as String)
                    .toList();
                final value = codes.contains(_selectedCode)
                    ? _selectedCode
                    : codes.first;
                return DropdownButtonFormField<String>(
                  initialValue: value,
                  decoration: const InputDecoration(
                    labelText: 'View school accounts',
                    prefixIcon: Icon(Icons.apartment_rounded),
                  ),
                  items: [
                    for (final school in snapshot.data!)
                      DropdownMenuItem(
                        value: school['code']! as String,
                        child: Text('${school['code']} · ${school['name']}'),
                      ),
                  ],
                  onChanged: (code) {
                    if (code == null) return;
                    _selectedCode = code;
                    _loadUsers();
                  },
                );
              },
            ),
          ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _users,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final accounts = snapshot.data!;
              if (accounts.isEmpty) {
                return const _EmptyState(
                  icon: Icons.manage_accounts_rounded,
                  title: 'No accounts found',
                  subtitle: 'Create a user account for this school.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 100),
                itemCount: accounts.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final account = accounts[index];
                  final role = account['role']! as String;
                  return Card(
                    child: ListTile(
                      leading: _IconBubble(
                        icon: _moduleIcon(role),
                        color: _roleColor(role),
                      ),
                      title: Text(
                        account['full_name']! as String,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${account['username']}  ·  ${roleLabel(role)}'
                        '${widget.user.isPlatformAdmin ? '  ·  ${account['login_school_code']}' : ''}',
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _AccountInput {
  const _AccountInput({
    required this.username,
    required this.name,
    required this.role,
    required this.password,
    required this.schoolCode,
    required this.grade,
    required this.section,
    required this.rollNumber,
    required this.subjects,
  });

  final String username;
  final String name;
  final String role;
  final String password;
  final String? schoolCode;
  final String grade;
  final String section;
  final String rollNumber;
  final String subjects;
}

class _AccountForm extends StatefulWidget {
  const _AccountForm({
    required this.actor,
    required this.schools,
    required this.defaultSchoolCode,
    this.roleOverride,
  });

  final LocalUser actor;
  final List<Map<String, Object?>> schools;
  final String defaultSchoolCode;
  final String? roleOverride;

  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  final _grade = TextEditingController();
  final _section = TextEditingController();
  final _roll = TextEditingController();
  final _subjects = TextEditingController();
  late String _role =
      widget.roleOverride ??
      (widget.actor.role == 'GR_Office' ? 'Student' : 'Teacher');
  late String _schoolCode = widget.defaultSchoolCode;
  bool _showPassword = false;

  List<String> get _availableRoles {
    if (widget.roleOverride != null) return [widget.roleOverride!];
    if (widget.actor.isPlatformAdmin) {
      return const [
        'IT_Admin',
        'Principal',
        'GR_Office',
        'FA',
        'Teacher',
        'Student',
        'Finance',
      ];
    }
    if (widget.actor.role == 'GR_Office') return const ['Student'];
    return const [
      'Principal',
      'GR_Office',
      'FA',
      'Teacher',
      'Student',
      'Finance',
    ];
  }

  @override
  void dispose() {
    _username.dispose();
    _name.dispose();
    _password.dispose();
    _grade.dispose();
    _section.dispose();
    _roll.dispose();
    _subjects.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _BottomSheetFrame(
    title: 'Create account',
    subtitle: 'Passwords are hashed and saved only on this phone.',
    child: Form(
      key: _formKey,
      child: Column(
        children: [
          if (widget.actor.isPlatformAdmin && widget.schools.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: _schoolCode,
              decoration: const InputDecoration(
                labelText: 'School',
                prefixIcon: Icon(Icons.apartment_rounded),
              ),
              items: [
                for (final school in widget.schools)
                  DropdownMenuItem(
                    value: school['code']! as String,
                    child: Text('${school['code']} · ${school['name']}'),
                  ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _schoolCode = value);
              },
            ),
          if (widget.actor.isPlatformAdmin) const SizedBox(height: 11),
          DropdownButtonFormField<String>(
            initialValue: _role,
            decoration: const InputDecoration(
              labelText: 'Role',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            items: [
              for (final role in _availableRoles)
                DropdownMenuItem(value: role, child: Text(roleLabel(role))),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _role = value);
            },
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _username,
            decoration: const InputDecoration(
              labelText: 'Unique SchoolSync ID',
            ),
            validator: _required,
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Full name'),
            validator: _required,
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _password,
            obscureText: !_showPassword,
            decoration: InputDecoration(
              labelText: 'Initial password',
              helperText: 'At least 8 characters',
              suffixIcon: IconButton(
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(
                  _showPassword ? Icons.visibility_off : Icons.visibility,
                ),
              ),
            ),
            validator: (value) =>
                (value ?? '').length < 8 ? 'Use at least 8 characters.' : null,
          ),
          if (_role == 'Student') ...[
            const SizedBox(height: 11),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _grade,
                    decoration: const InputDecoration(labelText: 'Grade'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: TextFormField(
                    controller: _section,
                    decoration: const InputDecoration(labelText: 'Section'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 11),
            TextFormField(
              controller: _roll,
              decoration: const InputDecoration(labelText: 'Roll number'),
            ),
          ],
          if (_role == 'Teacher') ...[
            const SizedBox(height: 11),
            TextFormField(
              controller: _subjects,
              decoration: const InputDecoration(
                labelText: 'Subjects / courses',
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.pop(
                context,
                _AccountInput(
                  username: _username.text,
                  name: _name.text,
                  role: _role,
                  password: _password.text,
                  schoolCode: _schoolCode,
                  grade: _grade.text,
                  section: _section.text,
                  rollNumber: _roll.text,
                  subjects: _subjects.text,
                ),
              );
            },
            child: const Text('Create account'),
          ),
        ],
      ),
    ),
  );
}

class StudentsPage extends StatefulWidget {
  const StudentsPage({required this.database, required this.user, super.key});

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<StudentsPage> createState() => _StudentsPageState();
}

class _StudentsPageState extends State<StudentsPage> {
  late Future<List<Map<String, Object?>>> _schools;
  Future<List<Map<String, Object?>>>? _students;
  String? _schoolCode;

  @override
  void initState() {
    super.initState();
    _schools = widget.database.schoolsFor(widget.user);
    if (widget.user.schoolId != null) {
      _students = widget.database.studentAccounts(
        widget.user,
        schoolId: widget.user.schoolId,
      );
    } else {
      _schoolCode = 'DEMO';
      _loadSchool('DEMO');
    }
  }

  Future<void> _loadSchool(String code) async {
    final schools = await _schools;
    final found = schools.where((school) => school['code'] == code);
    if (found.isEmpty) {
      setState(() => _students = Future.value([]));
      return;
    }
    setState(() {
      _schoolCode = code;
      _students = widget.database.studentAccounts(
        widget.user,
        schoolId: found.first['id']! as int,
      );
    });
  }

  Future<void> _createStudent() async {
    final schools = await _schools;
    if (!mounted) return;
    final result = await showModalBottomSheet<_AccountInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _AccountForm(
        actor: widget.user,
        schools: schools,
        defaultSchoolCode: _schoolCode ?? widget.user.schoolCode,
        roleOverride: 'Student',
      ),
    );
    if (result == null || !mounted) return;
    try {
      await widget.database.createAccount(
        widget.user,
        username: result.username,
        name: result.name,
        role: 'Student',
        password: result.password,
        schoolCode: result.schoolCode,
        grade: result.grade,
        section: result.section,
        rollNumber: result.rollNumber,
      );
      if (_schoolCode != null) await _loadSchool(_schoolCode!);
      if (mounted) _showSnack(context, 'Student registered on this device.');
    } catch (error) {
      _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Students')),
    floatingActionButton:
        widget.user.role == 'GR_Office' ||
            widget.user.role == 'Principal' ||
            widget.user.isPlatformAdmin
        ? FloatingActionButton.extended(
            onPressed: _createStudent,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Register student'),
          )
        : null,
    body: Column(
      children: [
        if (widget.user.isPlatformAdmin)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: _schools,
              builder: (context, snapshot) {
                if (!snapshot.hasData || snapshot.data!.isEmpty) {
                  return const SizedBox.shrink();
                }
                return DropdownButtonFormField<String>(
                  initialValue: _schoolCode,
                  decoration: const InputDecoration(labelText: 'School'),
                  items: [
                    for (final school in snapshot.data!)
                      DropdownMenuItem(
                        value: school['code']! as String,
                        child: Text('${school['code']} · ${school['name']}'),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) _loadSchool(value);
                  },
                );
              },
            ),
          ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _students,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final students = snapshot.data!;
              if (students.isEmpty) {
                return const _EmptyState(
                  icon: Icons.groups_rounded,
                  title: 'No student records',
                  subtitle: 'Registered students will appear here.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 94),
                itemCount: students.length,
                separatorBuilder: (context, index) => const SizedBox(height: 9),
                itemBuilder: (context, index) {
                  final student = students[index];
                  final grade = student['grade'] as String? ?? '';
                  final section = student['section'] as String? ?? '';
                  return Card(
                    child: ListTile(
                      leading: const _IconBubble(
                        icon: Icons.backpack_rounded,
                        color: SchoolColors.info,
                      ),
                      title: Text(
                        student['full_name']! as String,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${student['username']}  ·  Grade $grade${section.isEmpty ? '' : ' · $section'}'
                        '${(student['roll_number'] as String? ?? '').isEmpty ? '' : ' · Roll ${student['roll_number']}'}',
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class StudentAttendancePage extends StatefulWidget {
  const StudentAttendancePage({
    required this.database,
    required this.user,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<StudentAttendancePage> createState() => _StudentAttendancePageState();
}

class _StudentAttendancePageState extends State<StudentAttendancePage> {
  late Future<_StudentAttendanceData> _data;
  String? _selectedCourseKey;
  Map<int, String?> _statuses = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<_StudentAttendanceData> _load() async {
    final courses = await widget.database.firstPeriodCoursesFor(widget.user);
    final selected = courses.where(
      (course) => _courseKey(course) == _selectedCourseKey,
    );
    final course = selected.isNotEmpty
        ? selected.first
        : (courses.isEmpty ? null : courses.first);
    if (course == null) {
      _statuses = {};
      _selectedCourseKey = null;
      return _StudentAttendanceData(courses: courses, roster: const []);
    }
    _selectedCourseKey = _courseKey(course);
    final roster = await widget.database.studentAttendanceInClass(
      widget.user,
      grade: course['grade']! as String,
      section: course['section']! as String,
    );
    _statuses = {
      for (final student in roster)
        student['id']! as int: (student['status'] as String?) ?? 'Present',
    };
    return _StudentAttendanceData(courses: courses, roster: roster);
  }

  String _courseKey(Map<String, Object?> course) =>
      '${course['grade']}|${course['section']}|${course['subject']}';

  Future<void> _save(_StudentAttendanceData data) async {
    final course = data.courses.firstWhere(
      (item) => _courseKey(item) == _selectedCourseKey,
    );
    if (_statuses.values.any((status) => status == null)) {
      _showSnack(context, 'Select an attendance status for every student.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.database.saveStudentAttendance(
        widget.user,
        grade: course['grade']! as String,
        section: course['section']! as String,
        subject: course['subject']! as String,
        date: _todayLabel(),
        statuses: _statuses.map((id, status) => MapEntry(id, status!)),
      );
      if (!mounted) return;
      setState(() => _data = _load());
      _showSnack(context, 'Class attendance saved on this device.');
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Student attendance'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(() => _data = _load()),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: FutureBuilder<_StudentAttendanceData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        if (data.courses.isEmpty) {
          return const _AttendanceEmptyState(
            message: 'No first-period class is assigned to you for today. Attendance is available only for your scheduled first period.',
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
          children: [
            _AttendanceDateCard(),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _selectedCourseKey,
              decoration: const InputDecoration(
                labelText: 'First-period class',
              ),
              items: [
                for (final course in data.courses)
                  DropdownMenuItem(
                    value: _courseKey(course),
                    child: Text(
                      'Grade ${course['grade']} · ${course['section']} · ${course['subject']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _selectedCourseKey = value;
                  _data = _load();
                });
              },
            ),
            const SizedBox(height: 12),
            if (data.roster.isEmpty)
              const _AttendanceEmptyState(
                message: 'No active students are registered in this class.',
              )
            else
              for (final student in data.roster)
                _AttendanceStudentTile(
                  student: student,
                  status: _statuses[student['id']! as int],
                  onChanged: (status) =>
                      setState(() => _statuses[student['id']! as int] = status),
                ),
            if (data.roster.isNotEmpty) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _saving ? null : () => _save(data),
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_rounded),
                label: Text(_saving ? 'Saving…' : 'Save attendance'),
              ),
            ],
          ],
        );
      },
    ),
  );
}

class _StudentAttendanceData {
  const _StudentAttendanceData({required this.courses, required this.roster});

  final List<Map<String, Object?>> courses;
  final List<Map<String, Object?>> roster;
}

class TeacherAttendancePage extends StatefulWidget {
  const TeacherAttendancePage({
    required this.database,
    required this.user,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<TeacherAttendancePage> createState() => _TeacherAttendancePageState();
}

class _TeacherAttendancePageState extends State<TeacherAttendancePage> {
  late Future<List<Map<String, Object?>>> _teachers;
  Map<int, String?> _statuses = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<List<Map<String, Object?>>> _load() async {
    final teachers = await widget.database.teacherAttendanceFor(widget.user);
    _statuses = {
      for (final teacher in teachers)
        teacher['id']! as int: (teacher['status'] as String?) ?? 'Present',
    };
    return teachers;
  }

  void _refresh() => _teachers = _load();

  Future<void> _save() async {
    if (_statuses.values.any((status) => status == null)) {
      _showSnack(context, 'Select an attendance status for every teacher.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.database.saveTeacherAttendance(
        widget.user,
        date: _todayLabel(),
        statuses: _statuses.map((id, status) => MapEntry(id, status!)),
      );
      if (!mounted) return;
      setState(_refresh);
      _showSnack(context, 'Teacher attendance saved on this device.');
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Teacher attendance'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: _teachers,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final teachers = snapshot.data!;
        if (teachers.isEmpty) {
          return const _AttendanceEmptyState(
            message:
                'No active teacher accounts are registered in this school.',
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
          children: [
            _AttendanceDateCard(),
            const SizedBox(height: 12),
            for (final teacher in teachers)
              _AttendanceStudentTile(
                student: teacher,
                status: _statuses[teacher['id']! as int],
                onChanged: (status) =>
                    setState(() => _statuses[teacher['id']! as int] = status),
                personLabel: 'Teacher',
              ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_rounded),
              label: Text(_saving ? 'Saving…' : 'Save teacher attendance'),
            ),
          ],
        );
      },
    ),
  );
}

class MyAttendancePage extends StatefulWidget {
  const MyAttendancePage({
    required this.database,
    required this.user,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<MyAttendancePage> createState() => _MyAttendancePageState();
}

class _MyAttendancePageState extends State<MyAttendancePage> {
  late Future<List<Map<String, Object?>>> _history;

  @override
  void initState() {
    super.initState();
    _history = widget.database.studentAttendanceFor(widget.user);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My attendance')),
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: _history,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final history = snapshot.data!;
        if (history.isEmpty) {
          return const _AttendanceEmptyState(
            message: 'Your attendance records will appear here.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(18),
          itemCount: history.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final item = history[index];
            return Card(
              child: ListTile(
                leading: const _IconBubble(
                  icon: Icons.fact_check_rounded,
                  color: SchoolColors.primary,
                ),
                title: Text(
                  '${item['status']} · ${item['subject'] ?? 'Class'}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  'Grade ${item['grade']} · ${item['section']} · ${item['attendance_date']}',
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _AttendanceStudentTile extends StatelessWidget {
  const _AttendanceStudentTile({
    required this.student,
    required this.status,
    required this.onChanged,
    this.personLabel = 'Student',
  });

  final Map<String, Object?> student;
  final String? status;
  final ValueChanged<String?> onChanged;
  final String personLabel;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            student['full_name']! as String,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            '${student['username']} · $personLabel',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          DropdownButton<String>(
            value: status,
            isExpanded: true,
            hint: const Text('Select attendance status'),
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(value: 'Present', child: Text('Present')),
              DropdownMenuItem(value: 'Absent', child: Text('Absent')),
              DropdownMenuItem(value: 'Late', child: Text('Late')),
              DropdownMenuItem(value: 'Leave', child: Text('Leave')),
            ],
            onChanged: onChanged,
          ),
        ],
      ),
    ),
  );
}

class _AttendanceDateCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Card(
    color: SchoolColors.primary.withValues(alpha: 0.08),
    child: ListTile(
      leading: const Icon(Icons.today_rounded, color: SchoolColors.primary),
      title: const Text('Today', style: TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(_todayLabel()),
    ),
  );
}

class _AttendanceEmptyState extends StatelessWidget {
  const _AttendanceEmptyState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.event_busy_rounded,
            size: 42,
            color: SchoolColors.muted,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

String _todayLabel() {
  final date = DateTime.now();
  return '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class DocumentsPage extends StatefulWidget {
  const DocumentsPage({required this.database, required this.user, super.key});

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  late Future<_DocumentsData> _data;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<_DocumentsData> _load() async {
    final documents = await widget.database.documentsFor(widget.user);
    final courses = widget.user.role == 'Teacher'
        ? await widget.database.coursesFor(widget.user)
        : const <Map<String, Object?>>[];
    return _DocumentsData(documents: documents, courses: courses);
  }

  void _refresh() => _data = _load();

  Future<void> _upload() async {
    try {
      final data = await _data;
      if (!mounted) return;
      if (data.courses.isEmpty) {
        _showSnack(context, 'Assign a course before uploading materials.');
        return;
      }
      final upload = await showModalBottomSheet<_DocumentUpload>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _DocumentUploadForm(courses: data.courses),
      );
      if (upload == null || !mounted) return;
      await widget.database.saveDocument(
        widget.user,
        title: upload.title,
        description: upload.description,
        grade: upload.grade,
        section: upload.section,
        subject: upload.subject,
        fileName: upload.fileName,
        bytes: upload.bytes,
      );
      if (!mounted) return;
      setState(_refresh);
      _showSnack(context, 'Material uploaded and saved on this device.');
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<void> _open(Map<String, Object?> document) async {
    try {
      final path = await widget.database.documentPathFor(
        widget.user,
        document['id']! as int,
      );
      final result = await OpenFilex.open(path);
      if (!mounted) return;
      if (result.type != ResultType.done) {
        _showSnack(
          context,
          result.message.isEmpty
              ? 'No application could open this file.'
              : result.message,
        );
      }
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  Future<void> _download(Map<String, Object?> document) async {
    try {
      final path = await widget.database.documentPathFor(
        widget.user,
        document['id']! as int,
      );
      final bytes = await File(path).readAsBytes();
      final target = await FilePicker.saveFile(
        fileName: document['file_name']! as String,
        bytes: Uint8List.fromList(bytes),
      );
      if (!mounted || target == null) return;
      _showSnack(context, 'Saved a copy as ${document['file_name']}.');
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Course materials'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: widget.user.role == 'Teacher'
        ? FloatingActionButton.extended(
            onPressed: _upload,
            icon: const Icon(Icons.upload_file_rounded),
            label: const Text('Upload material'),
          )
        : null,
    body: FutureBuilder<_DocumentsData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final documents = snapshot.data!.documents;
        if (documents.isEmpty) {
          return const _AttendanceEmptyState(
            message: 'Authorized class materials will appear here.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(18),
          itemCount: documents.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final document = documents[index];
            return Card(
              child: ListTile(
                leading: const _IconBubble(
                  icon: Icons.menu_book_rounded,
                  color: SchoolColors.primary,
                ),
                title: Text(
                  document['title']! as String,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  'Grade ${document['grade']} · ${document['section']} · ${document['subject']}\n'
                  '${document['file_name']} · ${document['description']}',
                ),
                isThreeLine: true,
                onTap: () => _open(document),
                trailing: IconButton(
                  tooltip: 'Save a copy',
                  onPressed: () => _download(document),
                  icon: const Icon(Icons.download_rounded),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _DocumentsData {
  const _DocumentsData({required this.documents, required this.courses});

  final List<Map<String, Object?>> documents;
  final List<Map<String, Object?>> courses;
}

class _DocumentUpload {
  const _DocumentUpload({
    required this.title,
    required this.description,
    required this.grade,
    required this.section,
    required this.subject,
    required this.fileName,
    required this.bytes,
  });

  final String title;
  final String description;
  final String grade;
  final String section;
  final String subject;
  final String fileName;
  final Uint8List bytes;
}

class _DocumentUploadForm extends StatefulWidget {
  const _DocumentUploadForm({required this.courses});

  final List<Map<String, Object?>> courses;

  @override
  State<_DocumentUploadForm> createState() => _DocumentUploadFormState();
}

class _DocumentUploadFormState extends State<_DocumentUploadForm> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  String? _selectedCourseKey;
  PlatformFile? _file;
  Uint8List? _bytes;
  bool _picking = false;

  String _courseKey(Map<String, Object?> course) =>
      '${course['grade']}|${course['section']}|${course['subject']}';

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    setState(() => _picking = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'docx', 'pptx', 'png', 'jpg', 'jpeg'],
      );
      if (files.isEmpty) return;
      final file = files.single;
      final size = file.lengthSync() ?? await file.length();
      if (size == null) {
        throw StateError('The selected file size could not be determined.');
      }
      if (size > 10 * 1024 * 1024) {
        if (!mounted) return;
        _showSnack(context, 'Choose a file smaller than 10 MB.');
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        if (!mounted) return;
        _showSnack(context, 'The selected file could not be read.');
        return;
      }
      if (!mounted) return;
      setState(() {
        _file = file;
        _bytes = bytes;
      });
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final file = _file;
    final bytes = _bytes;
    final course = widget.courses.where(
      (item) => _courseKey(item) == _selectedCourseKey,
    );
    if (course.isEmpty) {
      _showSnack(context, 'Choose one of your assigned courses.');
      return;
    }
    if (file == null || bytes == null) {
      _showSnack(context, 'Select an actual file to upload.');
      return;
    }
    final selected = course.first;
    Navigator.pop(
      context,
      _DocumentUpload(
        title: _title.text.trim(),
        description: _description.text.trim(),
        grade: selected['grade']! as String,
        section: selected['section']! as String,
        subject: selected['subject']! as String,
        fileName: file.name,
        bytes: bytes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _BottomSheetFrame(
    title: 'Upload course material',
    subtitle: 'Files are stored privately on this device for your class.',
    child: Form(
      key: _formKey,
      child: Column(
        children: [
          TextFormField(
            controller: _title,
            decoration: const InputDecoration(labelText: 'Material title'),
            validator: _required,
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _selectedCourseKey,
            decoration: const InputDecoration(labelText: 'Assigned course'),
            items: [
              for (final course in widget.courses)
                DropdownMenuItem(
                  value: _courseKey(course),
                  child: Text(
                    'Grade ${course['grade']} · ${course['section']} · ${course['subject']}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) => setState(() => _selectedCourseKey = value),
            validator: (value) =>
                value == null ? 'Choose an assigned course.' : null,
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Description'),
            maxLines: 2,
            maxLength: 1000,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _picking ? null : _pickFile,
            icon: _picking
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.attach_file_rounded),
            label: Text(_file?.name ?? 'Choose PDF, Office, or image file'),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _picking ? null : _submit,
            icon: const Icon(Icons.cloud_upload_rounded),
            label: const Text('Save material'),
          ),
        ],
      ),
    ),
  );
}

class ResultsPage extends StatefulWidget {
  const ResultsPage({required this.database, required this.user, super.key});

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> {
  late Future<_ResultsData> _data;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<_ResultsData> _load() async {
    final results = await widget.database.examResultsFor(widget.user);
    final courses = widget.user.role == 'Teacher'
        ? await widget.database.coursesFor(widget.user)
        : const <Map<String, Object?>>[];
    return _ResultsData(results: results, courses: courses);
  }

  void _refresh() => _data = _load();

  Future<void> _openEntry() async {
    try {
      final data = await _data;
      if (!mounted) return;
      if (data.courses.isEmpty) {
        _showSnack(context, 'No course loads are assigned to your account.');
        return;
      }
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _ExamResultsForm(
          database: widget.database,
          teacher: widget.user,
          courses: data.courses,
          existingResults: data.results,
        ),
      );
      if (saved == true && mounted) {
        setState(_refresh);
        _showSnack(context, 'Examination results saved.');
      }
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.user.role == 'Student' ? 'My results' : 'Results'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: widget.user.role == 'Teacher'
        ? FloatingActionButton.extended(
            onPressed: _openEntry,
            icon: const Icon(Icons.edit_note_rounded),
            label: const Text('Enter marks'),
          )
        : null,
    body: FutureBuilder<_ResultsData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final results = snapshot.data!.results;
        if (results.isEmpty) {
          return _EmptyState(
            icon: Icons.query_stats_rounded,
            title: 'No examination results yet',
            subtitle: widget.user.role == 'Teacher'
                ? 'Enter marks for one of your assigned courses.'
                : 'Results for your school will appear here.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
          itemCount: results.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final item = results[index];
            final marks = item['marks_hundredths']! as int;
            final total = item['total_hundredths']! as int;
            final percent = marks * 100 / total;
            final color = percent >= 75
                ? SchoolColors.success
                : percent >= 60
                ? SchoolColors.warning
                : SchoolColors.danger;
            return Card(
              child: ListTile(
                leading: _IconBubble(
                  icon: Icons.query_stats_rounded,
                  color: color,
                ),
                title: Text(
                  '${item['subject']} · ${item['exam_type']}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${item['exam_date']}  ·  Grade ${item['grade']}-${item['section']}'
                  '${widget.user.role == 'Student' ? '' : '\n${item['student_name']} (${item['student_username']})'}',
                ),
                isThreeLine: widget.user.role != 'Student',
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${_formatHundredths(marks)} / ${_formatHundredths(total)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      '${percent.toStringAsFixed(1)}%',
                      style: const TextStyle(color: SchoolColors.muted),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _ResultsData {
  const _ResultsData({required this.results, required this.courses});

  final List<Map<String, Object?>> results;
  final List<Map<String, Object?>> courses;
}

class _ExamResultsForm extends StatefulWidget {
  const _ExamResultsForm({
    required this.database,
    required this.teacher,
    required this.courses,
    required this.existingResults,
  });

  final LocalDatabase database;
  final LocalUser teacher;
  final List<Map<String, Object?>> courses;
  final List<Map<String, Object?>> existingResults;

  @override
  State<_ExamResultsForm> createState() => _ExamResultsFormState();
}

class _ExamResultsFormState extends State<_ExamResultsForm> {
  static const _examTypes = [
    'Quiz',
    'Assignment',
    'Monthly Test',
    'First Term',
    'Mid-Term',
    'Final-Term',
    'Final Term',
    'Pre-Board / Send-Up',
  ];

  final _formKey = GlobalKey<FormState>();
  final _total = TextEditingController(text: '100');
  final _date = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  final Map<int, TextEditingController> _markFields = {};
  late int _courseId = widget.courses.first['id']! as int;
  late String _examType = _examTypes.first;
  late Future<List<Map<String, Object?>>> _roster = _loadRoster();
  bool _saving = false;

  Map<String, Object?> get _course =>
      widget.courses.singleWhere((course) => course['id'] == _courseId);

  Future<List<Map<String, Object?>>> _loadRoster() =>
      widget.database.studentsInClass(
        widget.teacher,
        grade: _course['grade']! as String,
        section: _course['section']! as String,
      );

  void _clearMarkFields() {
    for (final controller in _markFields.values) {
      controller.dispose();
    }
    _markFields.clear();
  }

  TextEditingController _markField(int studentId) =>
      _markFields.putIfAbsent(studentId, () {
        final matching = widget.existingResults.where(
          (item) =>
              item['student_user_id'] == studentId &&
              item['subject'] == _course['subject'] &&
              item['exam_type'] == _examType &&
              item['exam_date'] == _date.text,
        );
        final text = matching.isEmpty
            ? ''
            : _formatHundredths(matching.first['marks_hundredths']! as int);
        return TextEditingController(text: text);
      });

  @override
  void dispose() {
    _total.dispose();
    _date.dispose();
    _clearMarkFields();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_date.text) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _date.text = selected.toIso8601String().substring(0, 10);
      _clearMarkFields();
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final total = _parseHundredths(_total.text);
    if (total == null || total < 1 || total > 99999) {
      _showSnack(context, 'Total marks must be between 0.01 and 999.99.');
      return;
    }
    final marks = <int, int>{};
    for (final entry in _markFields.entries) {
      if (entry.value.text.trim().isEmpty) continue;
      final value = _parseHundredths(entry.value.text);
      if (value == null) {
        _showSnack(context, 'Enter marks with at most two decimal places.');
        return;
      }
      marks[entry.key] = value;
    }
    if (marks.isEmpty) {
      _showSnack(context, 'Enter marks for at least one student.');
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.database.saveExamResults(
        widget.teacher,
        grade: _course['grade']! as String,
        section: _course['section']! as String,
        subject: _course['subject']! as String,
        examType: _examType,
        examDate: _date.text,
        totalHundredths: total,
        marksByStudent: marks,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) _showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _BottomSheetFrame(
    title: 'Enter examination marks',
    subtitle: 'Only students in your assigned course can be graded. Blank marks are not changed.',
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _courseId,
            decoration: const InputDecoration(labelText: 'Course / class'),
            items: [
              for (final course in widget.courses)
                DropdownMenuItem(
                  value: course['id']! as int,
                  child: Text(
                    '${course['subject']} · ${course['grade']}-${course['section']}',
                  ),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _courseId = value;
                _clearMarkFields();
                _roster = _loadRoster();
              });
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _examType,
            decoration: const InputDecoration(labelText: 'Exam type'),
            items: [
              for (final type in _examTypes)
                DropdownMenuItem(value: type, child: Text(type)),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  _examType = value;
                  _clearMarkFields();
                });
              }
            },
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _date,
            readOnly: true,
            onTap: _pickDate,
            decoration: const InputDecoration(
              labelText: 'Exam date',
              suffixIcon: Icon(Icons.calendar_month_rounded),
            ),
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _total,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Total marks'),
            validator: (value) {
              final parsed = _parseHundredths(value ?? '');
              return parsed == null || parsed < 1 || parsed > 99999
                  ? 'Enter a total from 0.01 to 999.99.'
                  : null;
            },
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<Map<String, Object?>>>(
            future: _roster,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.data!.isEmpty) {
                return const Text('No active students are in this class.');
              }
              return Column(
                children: [
                  for (final student in snapshot.data!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${student['full_name']} · ${student['username']}',
                            ),
                          ),
                          SizedBox(
                            width: 106,
                            child: TextFormField(
                              controller: _markField(student['id']! as int),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Marks',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_rounded),
            label: Text(_saving ? 'Saving…' : 'Save marks'),
          ),
        ],
      ),
    ),
  );
}

class ExamSchedulePage extends StatefulWidget {
  const ExamSchedulePage({
    required this.database,
    required this.user,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<ExamSchedulePage> createState() => _ExamSchedulePageState();
}

class _ExamSchedulePageState extends State<ExamSchedulePage> {
  late Future<_ExamScheduleData> _data;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<_ExamScheduleData> _load() async {
    final exams = await widget.database.examsFor(widget.user);
    final courses = widget.user.role == 'FA'
        ? await widget.database.coursesFor(widget.user)
        : const <Map<String, Object?>>[];
    return _ExamScheduleData(exams: exams, courses: courses);
  }

  void _refresh() => _data = _load();

  Future<void> _addExam() async {
    try {
      final data = await _data;
      if (!mounted) return;
      if (data.courses.isEmpty) {
        _showSnack(context, 'Assign a course load before scheduling an exam.');
        return;
      }
      final input = await showModalBottomSheet<_ExamScheduleInput>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _ExamScheduleForm(courses: data.courses),
      );
      if (input == null || !mounted) return;
      await widget.database.scheduleExam(
        widget.user,
        grade: input.grade,
        subject: input.subject,
        examType: input.examType,
        examDate: input.date,
        startMinute: input.startMinute,
        endMinute: input.endMinute,
        room: input.room,
      );
      if (!mounted) return;
      setState(_refresh);
      _showSnack(context, 'Exam scheduled for Grade ${input.grade}.');
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.user.role == 'Student' ? 'My exam schedule' : 'Exam schedule',
      ),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: widget.user.role == 'FA'
        ? FloatingActionButton.extended(
            onPressed: _addExam,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Schedule exam'),
          )
        : null,
    body: FutureBuilder<_ExamScheduleData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final exams = snapshot.data!.exams;
        if (exams.isEmpty) {
          return const _EmptyState(
            icon: Icons.edit_calendar_rounded,
            title: 'No exams scheduled',
            subtitle: 'Exams for your grade will appear here.',
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
          itemCount: exams.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final exam = exams[index];
            final start = exam['start_minute'] as int?;
            final end = exam['end_minute'] as int?;
            final time = start == null || end == null
                ? 'Time to be announced'
                : '${_formatExamTime(start)}–${_formatExamTime(end)}';
            final room = exam['room']! as String;
            return Card(
              child: ListTile(
                leading: const _IconBubble(
                  icon: Icons.edit_calendar_rounded,
                  color: SchoolColors.warning,
                ),
                title: Text(
                  '${exam['subject']} · ${exam['exam_type']}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(
                  '${exam['exam_date']} · Grade ${exam['grade']}\n'
                  '$time${room.isEmpty ? '' : ' · $room'}',
                ),
                isThreeLine: true,
              ),
            );
          },
        );
      },
    ),
  );
}

class _ExamScheduleData {
  const _ExamScheduleData({required this.exams, required this.courses});

  final List<Map<String, Object?>> exams;
  final List<Map<String, Object?>> courses;
}

class _ExamScheduleInput {
  const _ExamScheduleInput({
    required this.grade,
    required this.subject,
    required this.examType,
    required this.date,
    required this.startMinute,
    required this.endMinute,
    required this.room,
  });

  final String grade;
  final String subject;
  final String examType;
  final String date;
  final int? startMinute;
  final int? endMinute;
  final String room;
}

class _ExamScheduleForm extends StatefulWidget {
  const _ExamScheduleForm({required this.courses});

  final List<Map<String, Object?>> courses;

  @override
  State<_ExamScheduleForm> createState() => _ExamScheduleFormState();
}

class _ExamScheduleFormState extends State<_ExamScheduleForm> {
  static const _examTypes = ['Quiz', 'Mid-Term', 'Final-Term', 'Assignment'];
  final _formKey = GlobalKey<FormState>();
  final _room = TextEditingController();
  final _date = TextEditingController(
    text: DateTime.now().toIso8601String().substring(0, 10),
  );
  late final _options = () {
    final seen = <String>{};
    return widget.courses.where((course) {
      final key = _courseKey(course);
      return seen.add(key);
    }).toList();
  }();
  late String _selectedCourse = _courseKey(_options.first);
  late String _examType = _examTypes.first;
  int _startMinute = 480;
  int _endMinute = 540;
  bool _includeTime = true;

  Map<String, Object?> get _course =>
      _options.singleWhere((course) => _courseKey(course) == _selectedCourse);

  String _courseKey(Map<String, Object?> course) =>
      '${course['grade']}|${course['subject']}';

  @override
  void dispose() {
    _room.dispose();
    _date.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_date.text) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected == null || !mounted) return;
    setState(() => _date.text = selected.toIso8601String().substring(0, 10));
  }

  Future<void> _pickTime({required bool start}) async {
    final minute = start ? _startMinute : _endMinute;
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    );
    if (selected == null || !mounted) return;
    setState(() {
      final value = selected.hour * 60 + selected.minute;
      if (start) {
        _startMinute = value;
      } else {
        _endMinute = value;
      }
    });
  }

  @override
  Widget build(BuildContext context) => _BottomSheetFrame(
    title: 'Schedule an exam',
    subtitle: 'Students in the selected grade will see this exam.',
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedCourse,
            decoration: const InputDecoration(labelText: 'Grade and subject'),
            items: [
              for (final course in _options)
                DropdownMenuItem(
                  value: _courseKey(course),
                  child: Text(
                    '${course['subject']} · Grade ${course['grade']}',
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _selectedCourse = value);
            },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _examType,
            decoration: const InputDecoration(labelText: 'Exam type'),
            items: [
              for (final type in _examTypes)
                DropdownMenuItem(value: type, child: Text(type)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _examType = value);
            },
          ),
          const SizedBox(height: 10),
          TextFormField(
            controller: _date,
            readOnly: true,
            onTap: _pickDate,
            decoration: const InputDecoration(
              labelText: 'Exam date',
              suffixIcon: Icon(Icons.calendar_month_rounded),
            ),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _includeTime,
            title: const Text('Set exam time'),
            onChanged: (value) => setState(() => _includeTime = value ?? false),
          ),
          if (_includeTime) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(start: true),
                    child: Text('Start ${_formatExamTime(_startMinute)}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickTime(start: false),
                    child: Text('End ${_formatExamTime(_endMinute)}'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          TextFormField(
            controller: _room,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Room (optional)'),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.pop(
                context,
                _ExamScheduleInput(
                  grade: _course['grade']! as String,
                  subject: _course['subject']! as String,
                  examType: _examType,
                  date: _date.text,
                  startMinute: _includeTime ? _startMinute : null,
                  endMinute: _includeTime ? _endMinute : null,
                  room: _room.text,
                ),
              );
            },
            icon: const Icon(Icons.save_rounded),
            label: const Text('Save exam'),
          ),
        ],
      ),
    ),
  );
}

int? _parseHundredths(String value) {
  final normalized = value.trim();
  if (!RegExp(r'^\d{1,3}(?:\.\d{1,2})?$').hasMatch(normalized)) return null;
  final parts = normalized.split('.');
  final whole = int.tryParse(parts.first);
  final fraction = parts.length == 1
      ? 0
      : int.tryParse(parts.last.padRight(2, '0'));
  if (whole == null || fraction == null) return null;
  return whole * 100 + fraction;
}

String _formatHundredths(int value) =>
    '${value ~/ 100}.${(value % 100).toString().padLeft(2, '0')}';

String _formatExamTime(int minute) {
  final hour24 = (minute ~/ 60) % 24;
  final hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
  final suffix = hour24 < 12 ? 'AM' : 'PM';
  return '$hour12:${(minute % 60).toString().padLeft(2, '0')} $suffix';
}

class RecordsPage extends StatefulWidget {
  const RecordsPage({
    required this.database,
    required this.user,
    required this.module,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;
  final SchoolModule module;

  @override
  State<RecordsPage> createState() => _RecordsPageState();
}

class _RecordsPageState extends State<RecordsPage> {
  late final _schoolCode = TextEditingController(
    text: widget.user.isPlatformAdmin ? 'DEMO' : widget.user.schoolCode,
  );
  late Future<List<Map<String, Object?>>> _records;
  bool _canCreate = false;

  @override
  void initState() {
    super.initState();
    _records = _load();
    _checkPermission();
  }

  Future<List<Map<String, Object?>>> _load() => widget.database.recordsFor(
    widget.user,
    widget.module.type,
    schoolCode: _schoolCode.text,
  );

  Future<void> _checkPermission() async {
    final permitted = await widget.database.canCreateRecord(
      widget.user,
      widget.module.type,
    );
    if (mounted) setState(() => _canCreate = permitted);
  }

  void _refresh() => setState(() => _records = _load());

  @override
  void dispose() {
    _schoolCode.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final result = await showModalBottomSheet<_RecordInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _RecordForm(
        module: widget.module,
        isPlatformAdmin: widget.user.isPlatformAdmin,
        schoolCode: _schoolCode.text,
      ),
    );
    if (result == null || !mounted) return;
    try {
      await widget.database.createRecord(
        widget.user,
        type: widget.module.type,
        title: result.title,
        details: result.details,
        status: result.status,
        ownerUsername: result.ownerUsername,
        schoolCode: result.schoolCode,
      );
      _refresh();
      if (mounted) _showSnack(context, '${widget.module.title} saved offline.');
    } catch (error) {
      _showError(context, error);
    }
  }

  Future<void> _reviewLeave(int id, String status) async {
    try {
      await widget.database.reviewLeave(widget.user, id, status);
      _refresh();
      if (mounted) _showSnack(context, 'Leave request $status.');
    } catch (error) {
      _showError(context, error);
    }
  }

  Future<void> _changeFeeStatus(int id, String status) async {
    try {
      await widget.database.updateFeeStatus(widget.user, id, status);
      _refresh();
      if (mounted) _showSnack(context, 'Fee record updated.');
    } catch (error) {
      _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.module.title),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: _canCreate
        ? FloatingActionButton.extended(
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
            label: Text(_actionLabel(widget.module.type)),
          )
        : null,
    body: Column(
      children: [
        if (widget.user.isPlatformAdmin)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
            child: TextField(
              controller: _schoolCode,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'School code',
                suffixIcon: IconButton(
                  tooltip: 'Load school',
                  onPressed: _refresh,
                  icon: const Icon(Icons.search_rounded),
                ),
              ),
              onSubmitted: (_) => _refresh(),
            ),
          ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _records,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final records = snapshot.data!;
              if (records.isEmpty) {
                return _EmptyState(
                  icon: widget.module.icon,
                  title: 'No ${widget.module.title.toLowerCase()} yet',
                  subtitle: _canCreate
                      ? 'Use the button below to add the first record.'
                      : 'New records for your role will appear here.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(18, 2, 18, 100),
                itemCount: records.length,
                separatorBuilder: (context, index) => const SizedBox(height: 9),
                itemBuilder: (context, index) => _RecordCard(
                  record: records[index],
                  module: widget.module,
                  user: widget.user,
                  onReview: (status) =>
                      _reviewLeave(records[index]['id']! as int, status),
                  onFeeStatus: (status) =>
                      _changeFeeStatus(records[index]['id']! as int, status),
                  onRecordTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => _RecordDetailPage(
                          database: widget.database,
                          user: widget.user,
                          record: records[index],
                          module: widget.module,
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({
    required this.database,
    required this.user,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late Future<List<Map<String, Object?>>> _notifications;
  bool _canCreate = false;
  String _priorityFilter = 'All';
  static const _priorities = ['All', 'Urgent', 'High', 'Normal'];
  static const _categories = [
    'All',
    'General',
    'Academic',
    'Holiday',
    'Event',
    'Exam',
    'Urgent',
  ];

  @override
  void initState() {
    super.initState();
    _refresh();
    _checkPermission();
  }

  void _refresh() =>
      _notifications = widget.database.recordsFor(widget.user, 'Announcements');

  Future<void> _checkPermission() async {
    final permitted = await widget.database.canCreateRecord(
      widget.user,
      'Announcements',
    );
    if (mounted) setState(() => _canCreate = permitted);
  }

  Future<void> _create() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'New Announcement',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: SchoolColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                decoration: const InputDecoration(labelText: 'Title'),
                onChanged: (v) => _title = v,
              ),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(labelText: 'Content'),
                maxLines: 3,
                onChanged: (v) => _content = v,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _priority,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: const [
                  DropdownMenuItem(value: 'Normal', child: Text('Normal')),
                  DropdownMenuItem(value: 'High', child: Text('High')),
                  DropdownMenuItem(value: 'Urgent', child: Text('Urgent')),
                ],
                onChanged: (v) => setState(() => _priority = v!),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _category,
                decoration: const InputDecoration(labelText: 'Category'),
                items: const [
                  DropdownMenuItem(value: 'General', child: Text('General')),
                  DropdownMenuItem(value: 'Academic', child: Text('Academic')),
                  DropdownMenuItem(value: 'Holiday', child: Text('Holiday')),
                  DropdownMenuItem(value: 'Event', child: Text('Event')),
                  DropdownMenuItem(value: 'Exam', child: Text('Exam')),
                ],
                onChanged: (v) => setState(() => _category = v!),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Publish'),
              ),
            ],
          ),
        ),
      ),
    );

    if (result == true && mounted) {
      try {
        await widget.database.createRecord(
          widget.user,
          type: 'Announcements',
          title: _title.trim(),
          details: _content.trim(),
          status: 'Published',
        );
        _refresh();
        if (mounted) _showSnack(context, 'Announcement published.');
      } catch (error) {
        _showError(context, error);
      }
    }
  }

  String _title = '';
  String _content = '';
  String _priority = 'Normal';
  String _category = 'General';

  Color _priorityColor(String priority) => switch (priority) {
    'Urgent' => Colors.red,
    'High' => Colors.orange,
    _ => Colors.blue,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Notifications'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: _canCreate
        ? FloatingActionButton.extended(
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
            label: const Text('New Announcement'),
          )
        : null,
    body: Column(
      children: [
        // Filters
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _priorityFilter,
                  decoration: const InputDecoration(
                    labelText: 'Priority',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  items: _priorities
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (v) => setState(() => _priorityFilter = v!),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: const InputDecoration(
                    labelText: 'Category',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  items: _categories
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setState(() => _category = v!),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _notifications,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              var list = snapshot.data!;
              if (_priorityFilter != 'All') {
                list = list
                    .where(
                      (r) => r['details']!.toString().contains(_priorityFilter),
                    )
                    .toList();
              }
              if (list.isEmpty) {
                return _EmptyState(
                  icon: Icons.notifications_none_rounded,
                  title: 'No notifications',
                  subtitle: _canCreate
                      ? 'Use the button below to publish the first announcement.'
                      : 'New announcements for your role will appear here.',
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 100),
                itemCount: list.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final record = list[index];
                  final title = record['title']! as String;
                  final details = record['details']! as String;
                  final status = record['status']! as String;
                  final createdBy = record['created_by_username'] as String?;
                  return Card(
                    child: ListTile(
                      leading: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: _priorityColor(status).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          status == 'Urgent'
                              ? Icons.error_rounded
                              : status == 'High'
                              ? Icons.priority_high_rounded
                              : Icons.notifications_rounded,
                          color: _priorityColor(status),
                        ),
                      ),
                      title: Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            details,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _priorityColor(status)
                                      .withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  status,
                                  style: TextStyle(
                                    color: _priorityColor(status),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (createdBy != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  'by $createdBy',
                                  style: const TextStyle(
                                    color: SchoolColors.muted,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _RecordInput {
  const _RecordInput({
    required this.title,
    required this.details,
    required this.status,
    required this.ownerUsername,
    required this.schoolCode,
  });

  final String title;
  final String details;
  final String status;
  final String? ownerUsername;
  final String? schoolCode;
}

class _RecordForm extends StatefulWidget {
  const _RecordForm({
    required this.module,
    required this.isPlatformAdmin,
    required this.schoolCode,
  });

  final SchoolModule module;
  final bool isPlatformAdmin;
  final String schoolCode;

  @override
  State<_RecordForm> createState() => _RecordFormState();
}

class _RecordFormState extends State<_RecordForm> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _owner = TextEditingController();
  late final _schoolCode = TextEditingController(text: widget.schoolCode);
  late String _status = _defaultStatus(widget.module.type);

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    _owner.dispose();
    _schoolCode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _BottomSheetFrame(
    title: 'Add ${widget.module.title}',
    subtitle: 'Saved to the school database on this device.',
    child: Form(
      key: _formKey,
      child: Column(
        children: [
          if (widget.isPlatformAdmin) ...[
            TextFormField(
              controller: _schoolCode,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'School code'),
              validator: _required,
            ),
            const SizedBox(height: 11),
          ],
          TextFormField(
            controller: _title,
            decoration: InputDecoration(
              labelText: _titleLabel(widget.module.type),
            ),
            validator: _required,
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _details,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: _detailsLabel(widget.module.type),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 11),
          TextFormField(
            controller: _owner,
            decoration: const InputDecoration(
              labelText: 'Optional student SchoolSync ID',
              helperText:
                  'Use a student ID to make a record private to that student.',
              prefixIcon: Icon(Icons.person_search_rounded),
            ),
          ),
          const SizedBox(height: 11),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [
              for (final status in _statuses(widget.module.type))
                DropdownMenuItem(value: status, child: Text(status)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _status = value);
            },
          ),
          const SizedBox(height: 17),
          FilledButton(
            onPressed: () {
              if (!_formKey.currentState!.validate()) return;
              Navigator.pop(
                context,
                _RecordInput(
                  title: _title.text,
                  details: _details.text,
                  status: _status,
                  ownerUsername: _owner.text.trim().isEmpty
                      ? null
                      : _owner.text.trim(),
                  schoolCode: widget.isPlatformAdmin ? _schoolCode.text : null,
                ),
              );
            },
            child: const Text('Save record'),
          ),
        ],
      ),
    ),
  );
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({
    required this.record,
    required this.module,
    required this.user,
    required this.onReview,
    required this.onFeeStatus,
    required this.onRecordTap,
  });

  final Map<String, Object?> record;
  final SchoolModule module;
  final LocalUser user;
  final ValueChanged<String> onReview;
  final ValueChanged<String> onFeeStatus;
  final VoidCallback onRecordTap;

  @override
  Widget build(BuildContext context) {
    final status = record['status'] as String? ?? 'Open';
    final canReview =
        module.type == 'Leave' &&
        const {'FA', 'Principal', 'Finance'}.contains(user.role) &&
        status == 'Pending';
    final canManageFee =
        module.type == 'Fees' &&
        const {'Finance', 'Principal'}.contains(user.role);
    final statusColor = _statusColor(status);
    return Card(
      child: InkWell(
        onTap: onRecordTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _IconBubble(icon: module.icon, color: module.color),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          record['title'] as String? ?? '',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          record['details'] as String? ?? '',
                          style: const TextStyle(
                            color: SchoolColors.muted,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: .11),
                      borderRadius: BorderRadius.circular(30),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (canReview) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => onReview('Rejected'),
                        icon: const Icon(Icons.close_rounded),
                        label: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => onReview('Approved'),
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
              ],
              if (canManageFee) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: PopupMenuButton<String>(
                    onSelected: onFeeStatus,
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'Paid', child: Text('Mark paid')),
                      PopupMenuItem(
                        value: 'Unpaid',
                        child: Text('Mark unpaid'),
                      ),
                      PopupMenuItem(
                        value: 'Overdue',
                        child: Text('Mark overdue'),
                      ),
                    ],
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.edit_note_rounded, size: 18),
                        SizedBox(width: 6),
                        Text('Update payment status'),
                      ],
                    ),
                  ),
                ),
              ],
              if (record['created_by_username'] != null) ...[
                const Divider(height: 19),
                Text(
                  'Added by ${record['created_by_username']}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: SchoolColors.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordDetailPage extends StatefulWidget {
  const _RecordDetailPage({
    required this.database,
    required this.user,
    required this.record,
    required this.module,
  });

  final LocalDatabase database;
  final LocalUser user;
  final Map<String, Object?> record;
  final SchoolModule module;

  @override
  State<_RecordDetailPage> createState() => _RecordDetailPageState();
}

class _RecordDetailPageState extends State<_RecordDetailPage> {
  bool _editing = false;
  late TextEditingController _titleController;
  late TextEditingController _detailsController;
  late String _status;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(
      text: widget.record['title'] as String? ?? '',
    );
    _detailsController = TextEditingController(
      text: widget.record['details'] as String? ?? '',
    );
    _status = widget.record['status'] as String? ?? 'Open';
  }

  @override
  void dispose() {
    _titleController.dispose();
    _detailsController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      await widget.database.updateRecord(
        widget.user,
        id: widget.record['id']! as int,
        type: widget.module.type,
        title: _titleController.text.trim(),
        details: _detailsController.text.trim(),
        status: _status,
      );
      if (!mounted) return;
      setState(() => _editing = false);
      _showSnack(context, '${widget.module.title} updated.');
    } catch (error) {
      if (mounted) _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final createdBy = record['created_by_username'] as String?;
    final createdAt = record['created_at'] as String?;
    final statusColor = _statusColor(_status);

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.module.title} Details'),
        actions: [
          IconButton(
            tooltip: _editing ? 'Cancel' : 'Edit',
            onPressed: () => setState(() => _editing = !_editing),
            icon: Icon(_editing ? Icons.close_rounded : Icons.edit_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _IconBubble(
                        icon: widget.module.icon,
                        color: widget.module.color,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _editing
                                ? TextField(
                                    controller: _titleController,
                                    autofocus: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Title',
                                      border: OutlineInputBorder(),
                                    ),
                                  )
                                : Text(
                                    record['title'] as String? ?? '',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 20,
                                    ),
                                  ),
                            const SizedBox(height: 8),
                            _editing
                                ? TextField(
                                    controller: _detailsController,
                                    maxLines: 3,
                                    decoration: const InputDecoration(
                                      labelText: 'Details',
                                      border: OutlineInputBorder(),
                                    ),
                                  )
                                : Text(
                                    record['details'] as String? ?? '',
                                    style: const TextStyle(
                                      color: SchoolColors.muted,
                                      height: 1.5,
                                    ),
                                  ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: .11),
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: _editing
                            ? DropdownButtonFormField<String>(
                                initialValue: _status,
                                decoration: const InputDecoration(
                                  labelText: 'Status',
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'Open',
                                    child: Text('Open'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Published',
                                    child: Text('Published'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Pending',
                                    child: Text('Pending'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Approved',
                                    child: Text('Approved'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Rejected',
                                    child: Text('Rejected'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Paid',
                                    child: Text('Paid'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Unpaid',
                                    child: Text('Unpaid'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Overdue',
                                    child: Text('Overdue'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Scheduled',
                                    child: Text('Scheduled'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Present',
                                    child: Text('Present'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Absent',
                                    child: Text('Absent'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Late',
                                    child: Text('Late'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'Leave',
                                    child: Text('Leave'),
                                  ),
                                ],
                                onChanged: (v) => setState(() => _status = v!),
                              )
                            : Text(
                                _status,
                                style: TextStyle(
                                  color: statusColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      ),
                    ],
                  ),
                  if (createdBy != null) ...[
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.person_rounded,
                          size: 16,
                          color: SchoolColors.muted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Added by $createdBy',
                          style: const TextStyle(
                            fontSize: 12,
                            color: SchoolColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (createdAt != null) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 16,
                          color: SchoolColors.muted,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Created: $createdAt',
                          style: const TextStyle(
                            fontSize: 12,
                            color: SchoolColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_editing) ...[
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => setState(() => _editing = false),
                            icon: const Icon(Icons.close_rounded),
                            label: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _save,
                            icon: const Icon(Icons.save_rounded),
                            label: const Text('Save changes'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    required this.database,
    required this.user,
    required this.onSignOut,
    required this.onUserChanged,
    super.key,
  });

  final LocalDatabase database;
  final LocalUser user;
  final Future<void> Function() onSignOut;
  final ValueChanged<LocalUser> onUserChanged;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  Future<void> _changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    final confirmation = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final result = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _BottomSheetFrame(
        title: 'Change password',
        subtitle: 'A new salted password hash is saved locally.',
        child: Form(
          key: formKey,
          child: Column(
            children: [
              TextFormField(
                controller: current,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
                validator: _required,
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: next,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
                validator: (value) => (value ?? '').length < 8
                    ? 'Use at least 8 characters.'
                    : null,
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: confirmation,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm new password',
                ),
                validator: (value) =>
                    value != next.text ? 'Passwords do not match.' : null,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) {
                    Navigator.pop(context, (current.text, next.text));
                  }
                },
                child: const Text('Update password'),
              ),
            ],
          ),
        ),
      ),
    );
    current.dispose();
    next.dispose();
    confirmation.dispose();
    if (result == null || !mounted) return;
    try {
      await widget.database.changePassword(widget.user, result.$1, result.$2);
      if (mounted) _showSnack(context, 'Password updated.');
    } catch (error) {
      _showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              const SchoolLogo(size: 54),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.user.name,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${roleLabel(widget.user.role)} · ${widget.user.schoolName}',
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${widget.user.schoolCode}  /  ${widget.user.username}',
                      style: const TextStyle(
                        color: SchoolColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      _ProfileAction(
        icon: Icons.lock_reset_rounded,
        title: 'Change password',
        subtitle: 'Update the password for this device account',
        onTap: _changePassword,
      ),
      const SizedBox(height: 9),
      const _ProfileAction(
        icon: Icons.storage_rounded,
        title: 'Local data',
        subtitle: 'Saved in the SchoolSync private SQLite database',
        trailing: Icon(Icons.check_circle_rounded, color: SchoolColors.success),
      ),
      const SizedBox(height: 9),
      const _ProfileAction(
        icon: Icons.sync_disabled_rounded,
        title: 'Cloud sync',
        subtitle: 'Offline demo data is separate and is not uploaded',
        trailing: Icon(Icons.wifi_off_rounded, color: SchoolColors.muted),
      ),
      const SizedBox(height: 18),
      OutlinedButton.icon(
        onPressed: widget.onSignOut,
        icon: const Icon(Icons.logout_rounded),
        label: const Text('Sign out'),
      ),
    ],
  );
}

class _ProfileAction extends StatelessWidget {
  const _ProfileAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      onTap: onTap,
      leading: Icon(icon, color: SchoolColors.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
    ),
  );
}

class _BottomSheetFrame extends StatelessWidget {
  const _BottomSheetFrame({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .9,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: SchoolColors.border,
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(21, 17, 21, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            color: SchoolColors.muted,
                            fontSize: 12,
                          ),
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
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(21, 0, 21, 22),
                child: child,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _IconBubble extends StatelessWidget {
  const _IconBubble({required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 43,
    height: 43,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Icon(icon, color: color, size: 22),
  );
}

class _StatsLoading extends StatelessWidget {
  const _StatsLoading();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 103,
    child: Center(child: CircularProgressIndicator()),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 66,
            height: 66,
            decoration: const BoxDecoration(
              color: Color(0xFFEFF6FF),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: SchoolColors.primary, size: 31),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: SchoolColors.muted),
          ),
        ],
      ),
    ),
  );
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: SchoolColors.danger,
            size: 36,
          ),
          const SizedBox(height: 10),
          const Text(
            'Could not load this data',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            error.toString(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: SchoolColors.muted),
          ),
        ],
      ),
    ),
  );
}

IconData _moduleIcon(String key) => switch (key) {
  'Schools' => Icons.apartment_rounded,
  'Student' || 'Students' => Icons.groups_rounded,
  'Teacher' || 'Teacher Attendance' => Icons.co_present_rounded,
  'Principal' || 'IT_Admin' => Icons.admin_panel_settings_rounded,
  'GR_Office' => Icons.assignment_ind_rounded,
  'FA' => Icons.event_available_rounded,
  'Accounts' => Icons.manage_accounts_rounded,
  'Attendance' => Icons.fact_check_rounded,
  'Results' => Icons.query_stats_rounded,
  'Fees' => Icons.account_balance_wallet_rounded,
  'Sections' => Icons.view_module_rounded,
  'Leave' => Icons.event_note_rounded,
  'Assignments' => Icons.assignment_rounded,
  'Payroll' => Icons.payments_rounded,
  _ => Icons.school_rounded,
};

Color _roleColor(String role) => switch (role) {
  'Student' => SchoolColors.info,
  'Teacher' => SchoolColors.success,
  'Finance' => SchoolColors.warning,
  'FA' => const Color(0xFF7C3AED),
  _ => SchoolColors.primary,
};

Color _statusColor(String status) => switch (status.toLowerCase()) {
  'approved' ||
  'paid' ||
  'present' ||
  'published' ||
  'active' => SchoolColors.success,
  'rejected' || 'absent' || 'overdue' => SchoolColors.danger,
  'pending' || 'unpaid' || 'open' || 'scheduled' => SchoolColors.warning,
  _ => SchoolColors.info,
};

String _actionLabel(String type) => switch (type) {
  'Leave' => 'New request',
  'Attendance' => 'Record attendance',
  'Results' => 'Enter results',
  'Fees' => 'Add fee record',
  'Announcements' => 'Post update',
  _ => 'Add record',
};

String _titleLabel(String type) => switch (type) {
  'Attendance' => 'Student / class and date',
  'Results' => 'Student and exam',
  'Fees' => 'Student and billing period',
  'Timetable' => 'Day and period',
  'Leave' => 'Leave request title',
  'Assignments' || 'Homework' => 'Assignment title',
  _ => 'Title',
};

String _detailsLabel(String type) => switch (type) {
  'Attendance' => 'Class, subject, date, and attendance status',
  'Results' => 'Subject, marks earned, and total marks',
  'Fees' => 'Amount, billing period, and payment notes',
  'Timetable' => 'Time, subject, teacher, grade, and section',
  'Leave' => 'Dates and reason',
  'Assignments' || 'Homework' => 'Instructions and due date',
  _ => 'Details',
};

String _defaultStatus(String type) => switch (type) {
  'Announcements' => 'Published',
  'Attendance' => 'Present',
  'Fees' => 'Unpaid',
  'Leave' => 'Pending',
  'Timetable' => 'Scheduled',
  _ => 'Open',
};

List<String> _statuses(String type) => switch (type) {
  'Attendance' => const ['Present', 'Absent', 'Late', 'Leave'],
  'Fees' => const ['Unpaid', 'Paid', 'Overdue'],
  'Leave' => const ['Pending', 'Approved', 'Rejected'],
  'Announcements' => const ['Published', 'Draft'],
  'Timetable' => const ['Scheduled', 'Cancelled'],
  'Results' => const ['Draft', 'Published'],
  _ => const ['Open', 'In Progress', 'Completed', 'Published'],
};

String? _required(String? value) =>
    value == null || value.trim().isEmpty ? 'This field is required.' : null;

void _showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

void _showError(BuildContext context, Object error) {
  _showSnack(context, error.toString().replaceFirst('Bad state: ', ''));
}

// ============================================================================
// FEES PAGE
// ============================================================================

class FeesPage extends StatefulWidget {
  const FeesPage({required this.database, required this.user, super.key});
  final LocalDatabase database;
  final LocalUser user;

  @override
  State<FeesPage> createState() => _FeesPageState();
}

class _FeesPageState extends State<FeesPage> {
  late Future<List<Map<String, Object?>>> _charges;

  bool get _canManage =>
      const {'Finance', 'IT_Admin', 'Principal'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() => _charges = widget.database.feesFor(widget.user);

  Future<void> _addCharge() async {
    final students = await widget.database.usersFor(
      widget.user,
      role: 'Student',
    );
    if (!mounted) return;
    if (students.isEmpty) {
      _showSnack(context, 'No active students found in this school.');
      return;
    }
    int selectedStudent = students.first['id']! as int;
    final titleCtrl = TextEditingController(text: 'Monthly Tuition Fee');
    final amountCtrl = TextEditingController(text: '5000');
    final dueCtrl = TextEditingController(text: _todayLabel());

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Create Fee Charge',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: SchoolColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: selectedStudent,
                decoration: const InputDecoration(labelText: 'Student'),
                items: [
                  for (final s in students)
                    DropdownMenuItem(
                      value: s['id']! as int,
                      child: Text('${s['full_name']} (${s['username']})'),
                    ),
                ],
                onChanged: (v) => setMState(() => selectedStudent = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Fee Title'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Amount (PKR)',
                  prefixText: 'Rs. ',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dueCtrl,
                decoration: const InputDecoration(
                  labelText: 'Due Date (YYYY-MM-DD)',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Save Fee Charge'),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      try {
        final amountRupees = int.tryParse(amountCtrl.text.trim()) ?? 0;
        await widget.database.createFeeCharge(
          widget.user,
          studentUserId: selectedStudent,
          title: titleCtrl.text.trim(),
          amountMinor: amountRupees * 100,
          dueDate: dueCtrl.text.trim(),
        );
        setState(_refresh);
        if (mounted) _showSnack(context, 'Fee charge created successfully.');
      } catch (e) {
        if (mounted) _showError(context, e);
      }
    }
  }

  Future<void> _recordPayment(Map<String, Object?> charge) async {
    final balance = ((charge['balance_minor']! as int) / 100.0).round();
    final amountCtrl = TextEditingController(text: balance.toString());
    final dateCtrl = TextEditingController(text: _todayLabel());
    String method = 'Cash';

    final recorded = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Record Payment: ${charge['title']}',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: SchoolColors.primary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Student: ${charge['student_name']}',
                style: const TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Amount Paid (PKR)',
                  prefixText: 'Rs. ',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Payment Method'),
                items: const [
                  DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                  DropdownMenuItem(
                    value: 'Bank Transfer',
                    child: Text('Bank Transfer'),
                  ),
                  DropdownMenuItem(
                    value: 'Online',
                    child: Text('Online / JazzCash'),
                  ),
                  DropdownMenuItem(value: 'Cheque', child: Text('Cheque')),
                ],
                onChanged: (v) => setMState(() => method = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dateCtrl,
                decoration: const InputDecoration(labelText: 'Payment Date'),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Confirm Payment'),
              ),
            ],
          ),
        ),
      ),
    );

    if (recorded == true && mounted) {
      try {
        final amountRupees = int.tryParse(amountCtrl.text.trim()) ?? 0;
        await widget.database.addFeePayment(
          widget.user,
          chargeId: charge['id']! as int,
          amountMinor: amountRupees * 100,
          paymentDate: dateCtrl.text.trim(),
          method: method,
        );
        setState(_refresh);
        if (mounted) _showSnack(context, 'Payment recorded successfully.');
      } catch (e) {
        if (mounted) _showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.user.role == 'Student' ? 'My Fees' : 'Fee Management'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: _canManage
        ? FloatingActionButton.extended(
            onPressed: _addCharge,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add Fee Charge'),
          )
        : null,
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: _charges,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snapshot.data!;
        if (list.isEmpty) {
          return const Center(
            child: Text(
              'No fee records found.',
              style: TextStyle(color: Colors.black54, fontSize: 16),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final item = list[index];
            final status = item['status'] as String? ?? 'Unpaid';
            final total = ((item['amount_minor']! as int) / 100.0)
                .toStringAsFixed(0);
            final paid = ((item['paid_minor']! as int) / 100.0).toStringAsFixed(
              0,
            );
            final balance = ((item['balance_minor']! as int) / 100.0)
                .toStringAsFixed(0);

            final badgeColor = switch (status) {
              'Paid' => SchoolColors.success,
              'Overdue' => Colors.red,
              _ => SchoolColors.warning,
            };

            return Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item['title']! as String,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor.withAlpha(30),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            status,
                            style: TextStyle(
                              color: badgeColor,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Student: ${item['student_name']}',
                      style: const TextStyle(
                        color: Colors.black87,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Due Date: ${item['due_date']}',
                      style: const TextStyle(
                        color: Colors.black54,
                        fontSize: 13,
                      ),
                    ),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Total: Rs. $total',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Paid: Rs. $paid',
                          style: const TextStyle(
                            color: Colors.green,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Balance: Rs. $balance',
                          style: TextStyle(
                            color: (int.tryParse(balance) ?? 0) > 0
                                ? Colors.red
                                : Colors.green,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    if (_canManage && status != 'Paid') ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: () => _recordPayment(item),
                          icon: const Icon(Icons.payment_rounded, size: 18),
                          label: const Text('Record Payment'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

// ============================================================================
// ADMISSIONS PAGE
// ============================================================================

class AdmissionsPage extends StatefulWidget {
  const AdmissionsPage({required this.database, required this.user, super.key});
  final LocalDatabase database;
  final LocalUser user;

  @override
  State<AdmissionsPage> createState() => _AdmissionsPageState();
}

class _AdmissionsPageState extends State<AdmissionsPage> {
  late Future<List<Map<String, Object?>>> _admissions;
  String? _statusFilter;

  bool get _canManage =>
      const {'IT_Admin', 'GR_Office', 'Principal'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() => _admissions = widget.database.admissionsFor(
    widget.user,
    status: _statusFilter,
  );

  Future<void> _newApplication() async {
    final nameCtrl = TextEditingController();
    final guardianCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: '0300-1234567');
    final gradeCtrl = TextEditingController(text: '7');
    final sectionCtrl = TextEditingController(text: 'A');
    final dobCtrl = TextEditingController(text: '2012-05-15');
    String gender = 'Male';
    final addressCtrl = TextEditingController(text: 'Main Campus Road');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'New Admission Application',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: SchoolColors.primary,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Applicant Full Name',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: guardianCtrl,
                  decoration: const InputDecoration(labelText: 'Guardian Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Guardian Phone',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: gradeCtrl,
                        decoration: const InputDecoration(labelText: 'Grade'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: sectionCtrl,
                        decoration: const InputDecoration(labelText: 'Section'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: gender,
                  decoration: const InputDecoration(labelText: 'Gender'),
                  items: const [
                    DropdownMenuItem(value: 'Male', child: Text('Male')),
                    DropdownMenuItem(value: 'Female', child: Text('Female')),
                  ],
                  onChanged: (v) => setMState(() => gender = v!),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: dobCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Date of Birth (YYYY-MM-DD)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: const Text('Submit Application'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      try {
        await widget.database.createAdmission(
          widget.user,
          applicantName: nameCtrl.text.trim(),
          guardianName: guardianCtrl.text.trim(),
          guardianPhone: phoneCtrl.text.trim(),
          appliedGrade: gradeCtrl.text.trim(),
          appliedSection: sectionCtrl.text.trim(),
          dateOfBirth: dobCtrl.text.trim(),
          gender: gender,
          address: addressCtrl.text.trim(),
        );
        setState(_refresh);
        if (mounted) _showSnack(context, 'Admission application submitted.');
      } catch (e) {
        if (mounted) _showError(context, e);
      }
    }
  }

  Future<void> _reviewApp(Map<String, Object?> app) async {
    final status = app['status'] as String;
    final id = app['id']! as int;

    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                app['applicant_name']! as String,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                ),
              ),
              Text(
                'Grade ${app['applied_grade']}-${app['applied_section']} | Guardian: ${app['guardian_name']}',
                style: const TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 16),
              if (status == 'Pending Review') ...[
                FilledButton.icon(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    await widget.database.reviewAdmission(
                      widget.user,
                      applicationId: id,
                      status: 'Approved',
                    );
                    setState(_refresh);
                    if (mounted) _showSnack(context, 'Application approved!');
                  },
                  icon: const Icon(Icons.check_circle_rounded),
                  label: const Text('Approve Application'),
                  style: FilledButton.styleFrom(
                    backgroundColor: SchoolColors.success,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    await widget.database.reviewAdmission(
                      widget.user,
                      applicationId: id,
                      status: 'Rejected',
                    );
                    setState(_refresh);
                    if (mounted) _showSnack(context, 'Application rejected.');
                  },
                  icon: const Icon(Icons.cancel_rounded),
                  label: const Text('Reject Application'),
                ),
              ],
              if (status == 'Approved') ...[
                FilledButton.icon(
                  onPressed: () async {
                    Navigator.of(ctx).pop();
                    final defaultUsername = 'std_${app['applied_grade']}_$id';
                    await widget.database.enrollAdmission(
                      widget.user,
                      applicationId: id,
                      username: defaultUsername,
                      password: demoPassword,
                      rollNumber: 'ROLL-$id',
                    );
                    setState(_refresh);
                    if (mounted)
                      _showSnack(
                        context,
                        'Enrolled as student: $defaultUsername',
                      );
                  },
                  icon: const Icon(Icons.person_add_rounded),
                  label: const Text('Enroll as Active Student'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Admissions'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: _canManage
        ? FloatingActionButton.extended(
            onPressed: _newApplication,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('New Admission'),
          )
        : null,
    body: Column(
      children: [
        // Status filters
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              for (final st in [
                null,
                'Pending Review',
                'Approved',
                'Enrolled',
                'Rejected',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(st ?? 'All'),
                    selected: _statusFilter == st,
                    onSelected: (_) {
                      setState(() {
                        _statusFilter = st;
                        _refresh();
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _admissions,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final list = snapshot.data!;
              if (list.isEmpty) {
                return const Center(
                  child: Text('No admission applications found.'),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final app = list[index];
                  final status = app['status'] as String;
                  final badgeColor = switch (status) {
                    'Enrolled' => Colors.teal,
                    'Approved' => SchoolColors.success,
                    'Rejected' => Colors.red,
                    _ => SchoolColors.warning,
                  };

                  return Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ListTile(
                      onTap: _canManage ? () => _reviewApp(app) : null,
                      title: Text(
                        app['applicant_name']! as String,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        'Grade ${app['applied_grade']}-${app['applied_section']} · Guardian: ${app['guardian_name']}',
                      ),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withAlpha(30),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          status,
                          style: TextStyle(
                            color: badgeColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

// ============================================================================
// COURSES & SUBJECTS PAGE
// ============================================================================

class CoursesPage extends StatefulWidget {
  const CoursesPage({required this.database, required this.user, super.key});
  final LocalDatabase database;
  final LocalUser user;

  @override
  State<CoursesPage> createState() => _CoursesPageState();
}

class _CoursesPageState extends State<CoursesPage> {
  late Future<List<Map<String, Object?>>> _courses;

  bool get _canManage =>
      const {'FA', 'Principal', 'IT_Admin'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() => _courses = widget.database.coursesFor(widget.user);

  Future<void> _assignCourse() async {
    final teachers = await widget.database.teacherAccounts(widget.user);
    if (!mounted) return;
    if (teachers.isEmpty) {
      _showSnack(context, 'No active teacher accounts found.');
      return;
    }

    int selectedTeacher = teachers.first['id']! as int;
    final gradeCtrl = TextEditingController(text: '6');
    final sectionCtrl = TextEditingController(text: 'A');
    final subjectCtrl = TextEditingController(text: 'Mathematics');
    final periodsCtrl = TextEditingController(text: '5');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Assign Course to Teacher',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: SchoolColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: selectedTeacher,
                decoration: const InputDecoration(labelText: 'Teacher'),
                items: [
                  for (final t in teachers)
                    DropdownMenuItem(
                      value: t['id']! as int,
                      child: Text('${t['full_name']} (${t['username']})'),
                    ),
                ],
                onChanged: (v) => setMState(() => selectedTeacher = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: subjectCtrl,
                decoration: const InputDecoration(labelText: 'Subject Name'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: gradeCtrl,
                      decoration: const InputDecoration(labelText: 'Grade'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: sectionCtrl,
                      decoration: const InputDecoration(labelText: 'Section'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: periodsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Weekly Periods'),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Assign Course'),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      try {
        final periods = int.tryParse(periodsCtrl.text.trim()) ?? 5;
        await widget.database.assignCourse(
          widget.user,
          grade: gradeCtrl.text.trim(),
          section: sectionCtrl.text.trim(),
          subject: subjectCtrl.text.trim(),
          teacherId: selectedTeacher,
          weeklyPeriods: periods,
        );
        setState(_refresh);
        if (mounted) _showSnack(context, 'Course assigned successfully.');
      } catch (e) {
        if (mounted) _showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Courses & Subjects'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: _canManage
        ? FloatingActionButton.extended(
            onPressed: _assignCourse,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Assign Course'),
          )
        : null,
    body: FutureBuilder<List<Map<String, Object?>>>(
      future: _courses,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final list = snapshot.data!;
        if (list.isEmpty) {
          return const Center(child: Text('No course assignments found.'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final item = list[index];
            return Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: SchoolColors.primary.withAlpha(25),
                  child: const Icon(
                    Icons.menu_book_rounded,
                    color: SchoolColors.primary,
                  ),
                ),
                title: Text(
                  item['subject']! as String,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  'Class ${item['grade']}-${item['section']} · Teacher: ${item['teacher_name']}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${item['weekly_periods']} periods/wk',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (_canManage)
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          color: Colors.red,
                        ),
                        onPressed: () async {
                          await widget.database.removeCourseAssignment(
                            widget.user,
                            item['id']! as int,
                          );
                          setState(_refresh);
                        },
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

// ============================================================================
// TIMETABLE PAGE
// ============================================================================

class TimetablePage extends StatefulWidget {
  const TimetablePage({required this.database, required this.user, super.key});
  final LocalDatabase database;
  final LocalUser user;

  @override
  State<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends State<TimetablePage> {
  late Future<List<Map<String, Object?>>> _lessons;
  String _selectedDay = 'Monday';
  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  bool get _canManage =>
      const {'FA', 'Principal', 'IT_Admin'}.contains(widget.user.role);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() => _lessons = widget.database.timetableFor(widget.user);

  Future<void> _addLesson() async {
    final teachers = await widget.database.teacherAccounts(widget.user);
    if (!mounted) return;
    if (teachers.isEmpty) {
      _showSnack(context, 'No active teacher accounts found.');
      return;
    }

    int selectedTeacher = teachers.first['id']! as int;
    String day = _selectedDay;
    int period = 1;
    final gradeCtrl = TextEditingController(text: '6');
    final sectionCtrl = TextEditingController(text: 'A');
    final subjectCtrl = TextEditingController(text: 'Mathematics');
    final roomCtrl = TextEditingController(text: 'Room 101');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMState) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add Timetable Lesson',
                style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: SchoolColors.primary,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: day,
                      decoration: const InputDecoration(labelText: 'Day'),
                      items: [
                        for (final d in _days)
                          DropdownMenuItem(value: d, child: Text(d)),
                      ],
                      onChanged: (v) => setMState(() => day = v!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: period,
                      decoration: const InputDecoration(labelText: 'Period'),
                      items: [
                        for (var i = 1; i <= 8; i++)
                          DropdownMenuItem(value: i, child: Text('Period $i')),
                      ],
                      onChanged: (v) => setMState(() => period = v!),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: selectedTeacher,
                decoration: const InputDecoration(labelText: 'Teacher'),
                items: [
                  for (final t in teachers)
                    DropdownMenuItem(
                      value: t['id']! as int,
                      child: Text('${t['full_name']} (${t['username']})'),
                    ),
                ],
                onChanged: (v) => setMState(() => selectedTeacher = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: subjectCtrl,
                decoration: const InputDecoration(labelText: 'Subject'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: gradeCtrl,
                      decoration: const InputDecoration(labelText: 'Grade'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: sectionCtrl,
                      decoration: const InputDecoration(labelText: 'Section'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: roomCtrl,
                      decoration: const InputDecoration(labelText: 'Room'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Add Lesson'),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved == true && mounted) {
      try {
        await widget.database.addTimetableEntry(
          widget.user,
          grade: gradeCtrl.text.trim(),
          section: sectionCtrl.text.trim(),
          day: day,
          period: period,
          subject: subjectCtrl.text.trim(),
          teacherId: selectedTeacher,
          room: roomCtrl.text.trim(),
        );
        setState(_refresh);
        if (mounted) _showSnack(context, 'Lesson added to timetable.');
      } catch (e) {
        if (mounted) _showError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Timetable Schedule'),
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: () => setState(_refresh),
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    floatingActionButton: _canManage
        ? FloatingActionButton.extended(
            onPressed: _addLesson,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add Lesson'),
          )
        : null,
    body: Column(
      children: [
        // Day selector tabs
        Container(
          color: SchoolColors.primary.withAlpha(15),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final day in _days)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(day),
                      selected: _selectedDay == day,
                      onSelected: (_) => setState(() => _selectedDay = day),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _lessons,
            builder: (context, snapshot) {
              if (snapshot.hasError) return _ErrorPanel(error: snapshot.error!);
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final all = snapshot.data!;
              final forDay = all
                  .where((l) => l['day'] == _selectedDay)
                  .toList();
              if (forDay.isEmpty) {
                return Center(
                  child: Text(
                    'No lessons scheduled for $_selectedDay.',
                    style: const TextStyle(color: Colors.black54),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: forDay.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = forDay[index];
                  return Card(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: SchoolColors.primary,
                        foregroundColor: Colors.white,
                        child: Text(
                          'P${item['period']}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      title: Text(
                        item['subject']! as String,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(
                        'Class ${item['grade']}-${item['section']} · Teacher: ${item['teacher_name']} · ${item['room']}',
                      ),
                      trailing: _canManage
                          ? IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                              onPressed: () async {
                                await widget.database.deleteTimetableEntry(
                                  widget.user,
                                  item['id']! as int,
                                );
                                setState(_refresh);
                              },
                            )
                          : null,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}
