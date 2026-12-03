# SchoolSync mobile verification report

Date: 2026-12-03. Branch: `feature/mobile-live-completion`.

## Executed checks

| Check | Result |
|---|---|
| `flutter pub get` | Passed; secure storage, native QR and URL-launcher dependencies resolved |
| `flutter analyze` | Passed with **no issues** |
| `flutter test` | Full suite passed with **38 tests** during integration (including the unchanged local demo regression suite); took about 15m24s |
| Final focused Flutter checks | **12 passed** using `flutter test test/live_integration_test.dart test/server_connect_screen_test.dart` after final live-client changes |
| `.venv\Scripts\python.exe tests/run_mobile_checks.py` | **209 passed**: 15 real-database integration/smoke tests and 194 isolated browser/security regressions |
| `flutter build apk --debug` | Passed; final artifact at `build/app/outputs/flutter-apk/app-debug.apk` |
| Android APK signature | `apksigner verify --verbose --print-certs`: verified, APK v2 signature, Android Debug certificate |
| Android manifest/package | `aapt dump badging`: `com.schoolsync.app`, version `2.0.0` / code `2`, min SDK 24, target SDK 36, Internet permission, ARM32/ARM64/x86_64 |

The final artifact SHA-256 is recorded below. The full local-demo suite was not repeatedly
rerun after changes confined to the online client; its source was preserved.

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

## Limits and prior failures

Initial checks exposed a missing assignment `section_ids` adapter field, the
MySQL OTP hash-width defect, a wrong CSV export endpoint name, and legacy unit
fixtures reaching SQL through an unmocked audit writer. These were corrected
and the final backend suite passed. The first full Flutter attempt hit the
terminal's ten-minute timeout; the later complete run passed. An initial APK
attempt timed out at two minutes; subsequent builds completed successfully.

`flutter doctor -v` reports missing Android command-line tools and no Android
device. The installed build tools/Gradle nevertheless built and verified the
APK. No emulator/physical-device testing, instrumented Android test, live email,
live AI generation, WhatsApp delivery, release signing, production deployment,
or full populated board/payroll/timetable mobile acceptance test is claimed.

## Final artifact record

Final `flutter analyze`: no issues. Final focused tests: 12 passed.
Final `flutter build apk --debug`: successful (72.7-second Gradle run).
Final `apksigner verify --verbose`: verified using APK Signature Scheme v2.

```text
Artifact: D:\Project\SchoolSync\flutter_app\build\app\outputs\flutter-apk\app-debug.apk
SHA-256: AD96D94CC8739BDA472A4DE5AC580312AB95E32CBF9B52D35C8BA4A5856F2FF3
```

Build outputs are intentionally excluded from Git. Release-signing instructions
and the ignored keystore-properties format are in README.md.
