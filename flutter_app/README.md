# SchoolSync Flutter mobile app

The default application is a native Material 3 client for the SchoolSync Flask
backend. Login and role-authorized workflows use HTTPS APIs and the same school
records as the website. See [API_INTEGRATION.md](API_INTEGRATION.md),
[FEATURE_PARITY.md](FEATURE_PARITY.md), and [TEST_REPORT.md](TEST_REPORT.md).

Backend changes in this branch need approved deployment before production can
serve the new mobile endpoints. No deployment has been performed.

## Build and run live mode

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

APK: `build/app/outputs/flutter-apk/app-debug.apk`.

Use your school's actual school code, username and password. The default origin
is the supplied Azure website. For a verified staging backend use
`--dart-define=SCHOOLSYNC_API_BASE_URL=https://your-staging-host` when building.
Only HTTPS origins are accepted in the live client.

The login screen includes **Apply / check admission status** for the original
private-code applicant workflow. Academic/finance document details and issued
certificates support native PDF preview, print and share. Initial Unicode-font
loading for PDF preview requires HTTPS connectivity; school records are not sent
to the font service.

## Release signing

Create and securely back up an Android upload key outside the repository:

```powershell
keytool -genkeypair -v -keystore C:\SecureKeys\schoolsync-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias schoolsync
```

Create ignored `android/key.properties` locally:

```properties
storeFile=C:/SecureKeys/schoolsync-upload.jks
storePassword=YOUR_PRIVATE_STORE_PASSWORD
keyAlias=schoolsync
keyPassword=YOUR_PRIVATE_KEY_PASSWORD
```

`android/app/build.gradle.kts` reads this private file for release signing;
release builds no longer silently use the debug signing key. Build using
`flutter build appbundle --release` (Play Store) or
`flutter build apk --release`. Configure your version/build number before
distribution; the existing Android project currently declares version 2.0.0/2.
Keep keys/passwords out of Git and use Play App Signing when publishing.
No signed release artifact has been generated in this session.

## Separate original offline demo

Build explicitly with `flutter run --dart-define=SCHOOLSYNC_DEMO_MODE=true`.
The following credentials and workflow notes apply **only to that demo**.
Its SQLite/private files are independent of the website and are never used as
a live-login fallback.

## Demo sign-in

Use the school code, ID, and password below:

| School code | SchoolSync ID | Role | Password |
|---|---|---|---|
| `PLATFORM` | `1` | Platform Administrator | `15963` |
| `DEMO` | `admin` | IT Admin | `Demo123!` |
| `DEMO` | `principal` | Principal | `Demo123!` |
| `DEMO` | `gr_user` | GR Office | `Demo123!` |
| `DEMO` | `fa_user` | Faculty Advisor | `Demo123!` |
| `DEMO` | `teacher1` | Teacher | `Demo123!` |
| `DEMO` | `student1` | Student | `Demo123!` |
| `DEMO` | `finance_user` | Finance | `Demo123!` |

The demo roster has 12 students in every Grade 6–12 A/B section. Subject
teachers are available as `demo_teacher_g<grade>_<subject>` (for example,
`demo_teacher_g9_science`); Grade 6 Mathematics for Section A remains
`teacher1`. Generated student and teacher accounts use `Demo123!`.

The extended roster is added once to the on-device `DEMO` school. Four weeks of
varied student/teacher attendance, Grades 9–12 internal midterms, and Grades
11–12 external-board result batches are included. Existing custom accounts and
other local schools are retained. The first-time extended seed may take longer
while individually salted PBKDF2 credentials are generated; subsequent starts
reuse the seeded data. Passwords are stored as salted PBKDF2 hashes.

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

## Original offline-demo limitations

- This demo mode has no online authentication, synchronization,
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
