# Mobile live integration progress

## Baseline audit — 2026-12-03

Branch: `feature/mobile-live-completion` (from `97d3209`). Existing working-tree
changes to Android manifest, dashboard, local database, admissions, tests, and
untracked development/database files belong to the existing workspace.

| Phase | Delivered state |
|---|---|
| 1 Audit | Baseline comparison recorded before live implementation; historical audit retained in FEATURE_PARITY.md |
| 2–3 API/authentication | HTTPS origin, CSRF bootstrap/rotation, secure session persistence, expiry/logout, school code, OTP recovery, original roles and switching |
| 4 Live repositories | Dedicated online repository; session-local read-only cache; no SQLite login/data fallback or write queue |
| 5 Dashboards | All six original role dashboards consume server data; separate platform catalog and school context |
| 6 Academics | Assigned courses, attendance/results, assignments/submissions/grading, homework extension, timetable/exam/availability and leave workflows |
| 7 Operations | Original fees/payroll/admissions/library/document workflows; certificate QR, board CSV/distribution/action adapters |
| 8 AI/communications | Native academic chat/document Q&A, notices/calendar/notifications and existing parent message/reminder workflows |
| 9 Verification | Disposable MySQL integration plus isolated browser/security regressions; native client/widget tests; see TEST_REPORT.md for final counts |
| 10 Android | Final debug APK built; Android v2 signature and package/permissions verified; SHA-256 in TEST_REPORT.md |

## Corrections found through real SQL tests

- Native assignment creation must pass the selected section in the original
  `section_ids` collection, not just the URL parameter.
- Existing MySQL OTP schema allowed six characters but recovery inserts a
  64-character hash. Added a non-destructive width migration and tested legacy
  schema upgrade and recovery end to end.
- Shared browser audit writers in older mocked unit fixtures were accidentally
  reaching SQL with fabricated IDs. The disposable runner isolates that shared
  writer for unit suites; real mobile integration retains actual audit writes.
- Corrected JSON API errors, account edit field contract, salary record links,
  and preserved server filenames when saving downloaded documents.

## Open release work / limits

Production/staging deployment requires approval and authorized test accounts.
Android device walkthroughs, native picker/secure-store/WhatsApp/QR behavior,
email delivery, provider AI calls, and full advanced board/timetable/payroll
action combinations have not been device/end-to-end validated. Public applicant
intake/status/correction screens and native PDF print/export parity remain
incomplete. Some complex administrative forms expose real IDs or comma-separated
columns rather than fully tailored editors. Local cache is memory-only. See the
current parity table for these distinctions rather than assuming every web
template has complete native parity.

Production database and deployment are not used for tests. Backend changes need
verification and deployment approval before the production APK can use new APIs.
