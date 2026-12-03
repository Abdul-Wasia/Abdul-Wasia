# Android acceptance plan — SchoolSync

**Prepared, not executed on a phone/emulator. Every device case below is NOT RUN.**
Host-side Flutter tests and APK signature checks are separate evidence and do
not establish native picker, Keystore, rendering, printing or camera behavior.

## Artifact and environment

| Item | Verified artifact |
|---|---|
| File | `flutter_app/build/app/outputs/flutter-apk/app-debug.apk` |
| SHA-256 | `AAC892F825EFF304F692218A7169ABC2649B46E30C5974020D3F664714B391BB` |
| Package | `com.schoolsync.app` |
| Version | `2.0.0` / code `2` |
| Signature | Android Debug RSA-2048, APK Signature Scheme v2 verified |
| Signer SHA-256 | `fb8aefb0555966556baf84f200c0cc8a16de0953684834e647fced6ee51ccbe2` |
| Minimum SDK | 24 |
| Target SDK | 36 |
| Built-in API origin | Supplied production Azure HTTPS origin |

The current production mobile bootstrap returns 404. Use this exact artifact
now only for installation/UI/unavailable-backend checks. Do not perform business
mutation acceptance against production before the approved deployment window.

For isolated integration/device acceptance, first have an approved staging
backend with its own MySQL data, private storage, secret key and mail routing.
The native origin is a compile-time setting, not a runtime URL selector. Preserve
the production-origin APK in secure artifact storage before building a separate
staging APK (the build otherwise overwrites the same output filename):

```powershell
# Future QA build only; replace the origin with the verified HTTPS staging host.
flutter build apk --debug --dart-define=SCHOOLSYNC_API_BASE_URL=https://YOUR-STAGING-HOST
Get-FileHash -Algorithm SHA256 -LiteralPath "flutter_app/build/app/outputs/flutter-apk/app-debug.apk"
```

Record a distinct staging checksum, source SHA, build log, package/signing
identity and actual origin. Never disable certificate verification or redirect
the phone directly to MySQL. The existing artifact's hash is not an embedded
source-SHA attestation; retain the build's provenance when producing a release.

## Setup and evidence rules

1. Use a clean emulator/test profile or dedicated Android device. Do not
   uninstall/clear an existing school user's app to bypass a signing mismatch.
2. Cover an API-24-compatible device/emulator and a current Android version,
   small and large screens, dark/light mode and increased system text size.
3. Create two isolated staging schools, six original school-role accounts in
   each, plus one multi-role account with the required role profiles. Use actual
   IDs returned by the website/API, not guessed database IDs.
4. Create a teacher-assigned first-period course for the actual server date,
   students, materials, a fee month, payroll profile, one-copy library book and
   applicant intake using original authorized web workflows.
5. Use synthetic staging documents and approved test inbox/provider accounts.
   Record pass/fail, timestamp, app/server/source SHA and sanitized request IDs.
   Do not record passwords, OTPs, cookies, private admission codes, student
   records or uploaded bytes in shared screenshots, logcat dumps or tickets.
6. Optional operator install commands, after selecting the intended test device:

   ```powershell
   adb devices -l
   adb -s DEVICE_SERIAL install -r "D:\Project\SchoolSync\flutter_app\build\app\outputs\flutter-apk\app-debug.apk"
   ```

## Acceptance matrix

All rows start **NOT RUN**. A test operator must attach actual evidence before
marking PASS; backend automated coverage is not a substitute for these cases.

| ID | Scenario | Required result |
|---|---|---|
| A01 | Install and cold launch | SchoolSync logo/native live login; no WebView wrapper or seeded SQLite login fallback; no storage/media permission demand |
| A02 | Wrong school, username, password | Clear server error; no login to another school or demo fallback; no secret in logs |
| A03 | Valid login for each of six roles | Correct school and original role identifier; only authorized native modules/actions |
| A04 | Session restart | Force-stop/relaunch restores a still-valid server-validated session; expired/disabled account returns to login |
| A05 | Logout | Local credential/cache state cleared, protected navigation closed, restart cannot restore signed-out identity |
| A06 | Password recovery | Test inbox receives OTP; wrong/expired OTP rejected; cooldown/attempt limits enforced; reset applies only to selected school/account |
| A07 | Role switching | Assigned role works; unassigned role denied; previous role's cached records/actions are not shown |
| A08 | School/platform switching | School admin cannot open platform functions; platform admin explicitly enters/leaves school; no previous-school cached data |
| A09 | Cross-school and ownership attacks | Approved QA API harness with current session and foreign IDs gets 403/404/empty scoped results, never another school's/student's attachment |
| A10 | Offline/timeout | Previously loaded data clearly labelled cached/read-only; writes unavailable/no queue; no success toast when server fails; reconnect/manual refresh confirms truth before retry |
| A11 | Rapid logout/switch while loading | Late responses cannot restore old identity/cookie or repopulate another workspace cache |
| A12 | IT Admin accounts/catalogs | Create/edit/status/roles/password/enrollment actions agree with browser records; forged foreign IDs are denied |
| A13 | Principal | Dashboard school statistics, academic overview, reports and leave decision agree with browser; no other-school totals |
| A14 | Faculty Advisor | Assign course/load, availability review, teacher attendance, timetable draft/publish and exams persist to website with original conflict rules |
| A15 | Teacher attendance | Actual assigned first-period roster only; status, half-day and required note save correctly; website reflects changes; unassigned course rejected |
| A16 | Assignments/homework | Teacher creates work; student submits actual text/file; text-only edit preserves attachment; teacher review/grade agrees with website; above-total marks rejected |
| A17 | Marks/results/timetable | Teacher's authorized marks and exam schedule visible to correct student/browser; published board records only follow existing publication rules |
| A18 | Finance | Fee structure/month-paid records, challans and defaulters agree with original tables; never manufacture a parallel partial-payment ledger |
| A19 | Payroll/salary | Known approved staging leave/attendance/profile inputs produce the same server calculation and teacher/finance slip; unauthorized roles denied |
| A20 | Library | One copy issued by concurrent authorized clients only once; return/retry does not inflate availability; personal loans and browser agree |
| A21 | Documents | Android picker/save work for supported types; invalid signature/oversize rejected; filenames/extensions preserved; private access denied after logout/for wrong owner |
| A22 | Public admissions | Native create/private-code lookup/corrections; foreign school/reference denied; only requested/missing documents replaceable; staff approve/enroll and student appears on website |
| A23 | PDFs | Preview/print/share report card, challan, salary and certificate; actual server values; no medical notes in academic profile export; Latin/Arabic names render correctly |
| A24 | Certificate QR | Scan externally on test device; correct HTTPS public SchoolSync host and actual issued certificate verification; no private file path |
| A25 | Notices/calendar/notifications | Audience/class/role rules, event dates and read markers match browser; unauthorized publication denied |
| A26 | AI | Configured staging academic chat, material Q&A, summary/quiz/study-plan prompts work; unrelated/foreign material denied; provider outage handled; keys remain on Flask |
| A27 | Parent communications | Only authorized guardian links/consented reminders; real test-provider delivery evidence distinguished from a mere UI launch/success response |
| A28 | Responsive/accessibility | No clipped forms/cards, keyboard obstruction or text overflow at large text size; dates/time, dark mode, back navigation and errors remain readable |
| A29 | Persistence | Staging app restart/redeploy retains uploads and school records via MySQL + persistent private storage; no ephemeral-file 404s |
| A30 | Production post-approval read checks | Exact production-origin APK logs into an approved test account and reads proper school data after release; production mutations require separate owner authorization |

## Release decision

- Block on any cross-school/role/file disclosure, lost upload, false write
  confirmation, duplicate finance/library record, or session surviving logout.
- Block on HTTP/mismatched-host certificate QR, unverifiable TLS, or private
  provider/database credentials in client artifacts/logs.
- Record printing/font first-use connectivity and provider availability. These
  external/native paths were not exercised in host-side verification.
- Debug signing is for acceptance only. Follow `flutter_app/README.md` for
  release signing and update the actual Android version fields before store
  distribution. `build.gradle.kts` currently hardcodes version 2.0.0/code 2.
