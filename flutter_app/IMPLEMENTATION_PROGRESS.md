# Mobile live integration progress

## Deployment blocker implementation

The subsequent release candidate removes worker-startup schema writes, adds
read-only fail-closed readiness and a separately approved migration-020 CLI,
and replaces automatic production deployment with checks-only push/PR runs and
explicit protected manual gates. Full local verification: **235 backend cases,
49 Flutter tests**, clean analyze, successful debug build/signature. See
`deployment/RELEASE_CANDIDATE.md` and the updated Azure runbook. No production
migration/deployment/main merge or enable-variable change is part of this work.
Executed GitHub Linux/Python 3.11/MySQL 8.4 backend checks now also pass all 235
tests; the release record links that job and the successful Flutter/Android job.

## Recheck following commit 39f837e — 2026-12-03

- Read-only production probes: `/login` returns the SchoolSync login page;
  `/api/auth/session` returns 404; anonymous `/api/mobile/user_info` returns 500.
  Production is reachable but is not ready for the new mobile client. No
  deployment or production login/write was performed.
- Fixed malformed public-admission INSERT SQL and its placeholder count. Added
  native application creation, private-code status lookup, document corrections,
  and explicit applicant-session closing using the existing admission handlers.
- A real SQL test now covers application → corrections → document approval →
  enrollment → student visibility on the browser account page.
- Fixed false-success reporting when a shared browser handler renders a page
  with a failure flash, and preserved attachments during text-only resubmission.
- Unified legacy mobile login/session URLs with canonical validation, throttling,
  CSRF rotation, active-account checks and audit logging.
- Added native PDF preview/print/share for report cards, challans, salary slips
  and issued certificates, including verification QR. Values are server-supplied;
  grades, fees and payroll calculations are not reimplemented on the phone.
- Added multipart JSON envelopes to preserve repeated fields alongside files;
  robust corrupt-session handling, redirect expiry, safe disposal, real date/time
  pickers, and half-day attendance/note controls.
- Recheck finished: `flutter analyze` clean, all 49 Flutter tests passed, all
  215 backend checks passed, and the rebuilt debug APK's Android signature
  verified. SHA-256 and exact limitations are in TEST_REPORT.md.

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
screens and native structured PDF exports are now implemented; exact browser
print-layout matching and physical-device printing remain unverified. Some complex administrative forms expose real IDs or comma-separated
columns rather than fully tailored editors. Local cache is memory-only. See the
current parity table for these distinctions rather than assuming every web
template has complete native parity.

Production database and deployment are not used for tests. Backend changes need
verification and deployment approval before the production APK can use new APIs.
