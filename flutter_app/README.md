# SchoolSync Flutter offline demo

This Flutter app is an offline demonstration backed by an on-device SQLite
database. It does not connect to the Flask website or synchronize with its
database. Its demo data is kept separately on the phone.

## Demo sign-in

Use the school code, ID, and password below:

| School code | SchoolSync ID | Role | Password |
|---|---|---|---|
| `PLATFORM` | `1` | Platform Administrator | `15963` |
| `DEMO` or `NORTH` | `admin` | IT Admin | `Demo123!` |
| `DEMO` or `NORTH` | `principal` | Principal | `Demo123!` |
| `DEMO` or `NORTH` | `gr_user` | GR Office | `Demo123!` |
| `DEMO` or `NORTH` | `fa_user` | Faculty Advisor | `Demo123!` |
| `DEMO` or `NORTH` | `teacher1` | Teacher | `Demo123!` |
| `DEMO` or `NORTH` | `student1` | Student | `Demo123!` |
| `DEMO` or `NORTH` | `finance_user` | Finance | `Demo123!` |

Demo users are seeded only when the corresponding demo school is initialized.
The seeding uses uniqueness constraints so repeated app starts do not duplicate
the sample records. Passwords are stored as salted PBKDF2 hashes.

## Implemented offline workflows

- School and account management with school-scoped records.
- Admission review, corrections, approval, and enrollment.
- Student and teacher attendance.
- Faculty Advisor teacher-attendance register; teacher class attendance is
  limited to courses scheduled for first period that day.
- Faculty Advisor course assignments and conflict-checked timetables.
- Student fee charges, partial payments, and payment history.
- Assignment creation, student text/file submissions, teacher grading, and
  submission feedback.
- Homework assignments with student text/file submissions, attachment access,
  resubmission, and teacher review.
- School-scoped library catalog, student loans, issue/return actions, overdue
  indicators, and return fines.
- Teacher entry of course-assigned exam marks; student-specific result views.
- Faculty Advisor exam scheduling; students see exams for their own grade.
- Teacher course-material picker/upload with private device storage and
  class-scoped student access, opening, and save-a-copy actions.

Use `flutter analyze` and `flutter test` from this directory. Build a release APK
with `flutter build apk --release`.

## Known gaps and limitations

- This demo has no Flask API client, online authentication, synchronization,
  pending-change queue, or conflict resolution. Local records are not shared
  with the web application.
- Web workflows still missing or incomplete include board-result imports and
  report cards, student-document verification, homework grading, payroll,
  leave/notice workflows, analytics, and complete
  notification/calendar behavior.
- The Platform Administrator's demo password is not yet required to change on
  first login. Do not reuse these demo credentials for real accounts.
- APK builds use the Android debug signing key and are for testing, not store
  distribution.
- Emulator and physical-device behavior (including airplane mode, restart
  persistence, and native file picking/open/save dialogs) must be verified on a
  device before claiming device-level validation.
