# SchoolSync mobile verification report

## Deployment-safe candidate pass (subsequent implementation)

Freshly executed for the startup/migration/workflow fixes: **235 backend checks,
49 full Flutter tests**, no Flutter analysis issues, successful debug APK build
and APK v2 signature verification. Artifact SHA-256 remains
`AAC892F825EFF304F692218A7169ABC2649B46E30C5974020D3F664714B391BB`.
See `deployment/RELEASE_CANDIDATE.md` for the successful GitHub Python 3.11/MySQL
8.4 backend job (235 tests) and Linux Flutter build/test/signature job links.
Database checks use disposable local/CI MySQL. Android device acceptance remains
NOT RUN. The sections below preserve earlier integration/predeployment results.

Date: 2026-12-03. Branch: `feature/mobile-live-completion`.

## Recheck after 39f837e

Read-only production checks: `/login` serves the SchoolSync login page;
`/api/auth/session` returns **404**; anonymous `/api/mobile/user_info` returns
**500**. No production credentials, records or deployment were used. The APK
needs an approved backend deployment before production API acceptance testing.

Additional verification covers the native applicant screen, PDF bytes and QR,
malformed secure-storage state, redirect expiry, pending-session disposal,
multipart list preservation, actual public admissions/correction/review/enrollment
SQL, browser visibility, attachment preservation and false-success prevention.
Final recheck completed: 49 Flutter tests and 215 backend checks passed; the
rebuilt APK signature verifies. The artifact record below is for this recheck.

## Executed checks

| Check | Result |
|---|---|
| `flutter pub get` | Passed; secure storage, native QR and URL-launcher dependencies resolved |
| `flutter analyze` | Passed with **no issues** |
| `flutter test` | Full suite passed with **49 tests**, including the preserved local-demo regressions; took 18m20s |
| Final focused Flutter checks | **21 passed** using `flutter test test/live_integration_test.dart test/server_connect_screen_test.dart`, rerun after the final native HTTP/session corrections |
| `.venv\Scripts\python.exe tests/run_mobile_checks.py` | **215 passed**: 21 real-database integration/smoke tests and 194 isolated browser/security regressions |
| `flutter build apk --debug` | Passed; final artifact at `build/app/outputs/flutter-apk/app-debug.apk` |
| Android APK signature | `apksigner verify --verbose --print-certs`: verified, APK v2 signature, Android Debug certificate |
| Android manifest/package | `aapt dump badging`: `com.schoolsync.app`, version `2.0.0` / code `2`, min SDK 24, target SDK 36, Internet permission, ARM32/ARM64/x86_64 |

The final artifact SHA-256 is recorded below. The complete Flutter suite passed
with the new admissions/PDF features. Final native-only HTTP-header and role
refresh corrections were then verified by rerunning all 21 client/widget checks;
the 28 local-demo checks were not repeated after those native-only corrections.
Unrelated local-demo work remains preserved in the working tree.

## Database test isolation

`tests/run_mobile_checks.py` creates a new local MySQL 8.0.46 server process in
an approved temporary directory, chooses a random loopback port, disables MySQL
X/network exposure outside loopback and binary logging, and initializes only a
disposable schema. It overrides all database connection configuration before
importing Flask. The server is shut down after the suite. It never connects to
Azure production or reads/reuses production database credentials.

The runner deliberately restores the original six-character OTP column before
Flask initialization to exercise its safe widening migration. Hosted-demo tests
create/drop their own randomly named local databases. Older mocked unit suites
isolate the shared audit writer, which otherwise attempts writes with fabricated
foreign-key IDs; mobile integration tests retain actual SQL/audit operations.

The local test engine is MySQL 8.0, **not an Azure MySQL 8.4 acceptance test**.
Production parity, deployment and Azure-specific behavior still need authorized
staging verification. PostgreSQL compatibility was not retested in this pass.

## Security and consistency evidence

- Anonymous mobile requests receive JSON 401; missing CSRF is rejected.
- Six role catalogs/top-level modules load from real school records.
- Student access to administrative/whole-school legacy APIs is denied.
- Disabled account and expired-session access clears the session.
- School IDs come from the authenticated session; foreign fee writes and course
  lookups are denied; foreign analytics grades return 404.
- Role switching accepts assigned roles and rejects unassigned roles.
- Platform context cannot read school modules until explicitly entered, and can
  return to platform mode without retaining school-module access.
- Mobile notices are visible in the browser and persisted with the same school.
- Mobile fee changes update `student_fees`, rather than a parallel ledger.
- Assignment creation, student multipart submission, teacher grading and
  student-owned file download use the original browser tables/private storage.
- Homework authoring/submission/grading uses the original tables; marks above
  the total are rejected and protected attachments enforce roles.
- Student document bytes are uploaded/downloaded with authorization; issued
  certificates include an actual server verification URL for native QR display.
- Recovery stores hashed OTPs, requires verification and updates the selected
  account; the corrected schema is exercised rather than only mocked SQL.
- Library writes cannot issue an exhausted copy and update inventory atomically.
- Client tests cover HTTPS-only origins, CSRF/cookie rotation, password
  non-persistence, secure-session restoration/deletion, redirects/HTML errors,
  authorization-safe read-only cache, filename preservation, native startup,
  role navigation, and late-response account isolation.
- Actual public-admission SQL is exercised through creation, private-code lookup,
  cross-school denial, corrections, all required document approvals, enrollment,
  and the enrolled student's visibility on the original browser account page.
- A populated board fixture exercises batch receipt, per-student marks,
  publication, report-card visibility and document handover in original tables.
- Failed HTML workflow renders cannot become successful JSON writes. Text-only
  resubmission retains existing assignment/homework attachments. Multipart JSON
  envelopes preserve repeated fields alongside uploaded bytes.
- Bodyless GET requests tolerate legacy native JSON Content-Type headers. New
  client GETs omit Content-Type; JSON POSTs include it. A real SQL API regression
  verifies bootstrap, user-info and module reads with the legacy headers.
- Native PDF generation and applicant status UI are tested without a WebView or
  real email/AI/provider calls. Unicode font downloads and physical printing are
  not part of these host-side tests.

## Limits and prior failures

Initial checks exposed a missing assignment `section_ids` adapter field, the
MySQL OTP hash-width defect, a wrong CSV export endpoint name, and legacy unit
fixtures reaching SQL through an unmocked audit writer. These were corrected
and the final backend suite passed. The first full Flutter attempt hit the
terminal's ten-minute timeout; the later complete run passed. An initial APK
attempt timed out at two minutes; subsequent builds completed successfully.
The recheck also found malformed public-admission SQL and false-success renders;
both now have real SQL regressions. An added board test initially used a section
name wider than the original schema permits; its synthetic fixture was corrected.

`flutter doctor -v` reports missing Android command-line tools and no Android
device. The installed build tools/Gradle nevertheless built and verified the
APK. No emulator/physical-device testing, instrumented Android test, live email,
live AI generation, WhatsApp delivery, release signing, production deployment,
or full populated board/payroll/timetable mobile acceptance test is claimed.

## Final artifact record

Final `flutter analyze`: no issues. Complete Flutter suite: 49 passed.
Final `flutter build apk --debug`: successful (33.8-second Gradle run).
Final `apksigner verify --verbose`: verified using APK Signature Scheme v2.

```text
Artifact: D:\Project\SchoolSync\flutter_app\build\app\outputs\flutter-apk\app-debug.apk
SHA-256: AAC892F825EFF304F692218A7169ABC2649B46E30C5974020D3F664714B391BB
```

Build outputs are intentionally excluded from Git. Release-signing instructions
and the ignored keystore-properties format are in README.md.
