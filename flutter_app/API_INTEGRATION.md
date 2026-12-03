# SchoolSync native API integration

## Data path and deployment

`Flutter → HTTPS Flask → the website's configured database`

The default server is
`https://schoolsync-h8buakh5asdpawf5.indiasouthcentral-01.azurewebsites.net`.
The APK contains no database connection settings or AI provider keys. Configure
Azure MySQL (`schoolsync.mysql.database.azure.com`, database `schoolsync`) using
the existing Flask environment, including its CA/identity verification settings.
The app neither chooses a database backend nor creates a separate live ledger.

### Production recheck

Read-only probes on 2026-12-03 confirmed that `/login` serves SchoolSync, while
`/api/auth/session` returns 404 and anonymous `/api/mobile/user_info` returns 500.
These are observed HTTP results, not a diagnosis of the production database.
The native client now explicitly reports missing API deployment before sending
login credentials. No credentials or production writes were used in the probes.

**The backend changes in this branch must be deployed after approval.** The
current production service has not been deployed or exercised using school
credentials. A backend lacking these endpoints produces a clear API error;
the app never falls back to SQLite records.

## Source layout

- `lib/main.dart`: live mode by default; compile-time opt-in offline demo.
- `lib/live_app.dart`: session state, native sign-in, email/OTP recovery.
- `lib/api_service.dart`: HTTPS client, CSRF, cookies, secure storage, errors,
  timeouts, multipart uploads, binary downloads. Older typed endpoint methods
  remain for source compatibility; new screens use `LiveRepository`.
- `lib/live_repository.dart`: live module reads/actions, session-local read-only
  cache. All cache is invalidated after writes, role/school changes, and logout.
- `lib/screens/live_workspace.dart`: Material 3 navigation, role dashboards,
  record/detail views, validated native forms, attendance/marks controls, file
  picker/save dialogs, certificate QR, academic chat and document Q&A.
- `lib/screens/applicant_screen.dart`: native public admissions, private-code
  lookup and correction uploads, independent of school staff role permissions.
- `lib/document_pdf.dart` and `lib/screens/document_preview_screen.dart`:
  structured, paginated native PDF exports of already-authorized server data.
- `routes/mobile_routes.py`: explicit, role-restricted API registry. Each entry
  names a known decorated Flask handler and its permitted path parameters.
- `utils/mobile_responses.py`: shared presentation boundary. Browser requests
  still render templates; mobile handlers return sanitized JSON context. This
  does not scrape HTML, embed browser pages, or bypass the original decorators.

## Session protocol

1. `GET /api/auth/session` creates an anonymous Flask session and CSRF token.
2. `POST /api/auth/login` sends JSON `school_code`, `username`, `password`, the
   cookie and `X-CSRFToken`. Successful login clears prior session state and
   rotates the CSRF token. Failed logins use the existing IP throttle.
3. Store the signed Flask cookie and CSRF token with `flutter_secure_storage`,
   keyed by server origin. Passwords are never persisted. Every API response
   publishes the latest CSRF token via `X-CSRFToken`.
4. On restart, `GET /api/auth/user_info` and the module catalog validate access.
   Mobile requests recheck the active account, school, role, and platform mode.
   Flask's existing inactivity and school-expiry controls still apply.
5. `POST /api/auth/switch-role` accepts only an assigned original role identifier.
   Reload identity and clear cache. Platform school switching is an explicit
   POST action; `POST /api/mobile/v1/platform` returns to platform context.
6. `POST /api/auth/logout` clears the server session. Client secure state and
   cache are cleared even if the connection fails. A 401 also clears local
   identity and closes protected navigation.

TLS validation is never disabled. Native requests do not follow HTTP redirects
with session credentials. JSON/HTML error handling prevents Azure error pages
from becoming decoding crashes. Requests time out after 30 seconds; writes are
not automatically replayed.

Recovery uses `/api/auth/forgot-password`, `/verify-otp`, and `/reset-password`.
OTPs are stored as SHA-256 digests. Reset verification expires after ten minutes
and is bound to a single user in the selected school. Delivery uses the existing
Flask email provider. Re-requesting a code observes the existing cooldown.

## Module protocol

| Method | Path | Contract |
|---|---|---|
| GET | `/api/mobile/v1/modules` | Current server identity and role-authorized module IDs/titles |
| GET | `/api/mobile/v1/modules/<id>` | `data`, native `filters`, and role-authorized `actions` with form field schemas |
| POST | `/api/mobile/v1/modules/<id>/actions/<action>` | JSON scalars/lists or multipart form fields/files; invokes the original validated workflow |
| GET | `/api/mobile/v1/files/<kind>` | Authorized binary response, using record IDs rather than device/server paths |

Original database IDs are used. For detail modules pass named IDs as query
parameters; mutations include the same IDs in their body. Fields such as
`student_ids`, `section_ids`, `available_slots`, and `roles` are JSON arrays.
Attendance sends `status_<record ID>`; marks send `marks_<student ID>`. Teacher
availability slots use the original `Monday|1` representation, displayed using
native chips. Fields without a populated lookup expose the actual record ID
shown in the associated list.

Multipart requests can send a `payload` JSON object plus named binary files.
`security/mobile_payload.py` preserves JSON arrays as repeated form values;
JSON and multipart use the same browser validation. Mixed envelope/scalar fields
are rejected. Failed browser renders containing danger/error/warning messages
return an API failure rather than a false success toast.

## Native applicant API

The original website authenticates applicants using an unguessable application
reference and private access code. These APIs preserve that workflow and CSRF
protection; they do not grant a school role or allow record lookup by student ID.

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/mobile/public/admissions?school_code=...` | Explicit school/intake/grade/form metadata |
| POST | `/api/mobile/public/admissions` | Original validated application and optional document uploads |
| POST | `/api/mobile/public/admissions/lookup` | Verify school, application reference and private code |
| GET | `/api/mobile/public/admissions/status` | Status/documents for the verified applicant session |
| POST | `/api/mobile/public/admissions/corrections` | Only missing/requested replacement documents |
| POST | `/api/mobile/public/admissions/close` | Clear the private applicant session |

Creation returns the new access code once with no-store headers. It is hashed in
the database, redacted from staff/status responses, and not stored as a password
by Flutter. Selecting another school does not grant access to the application.
The native lookup sends `access_token` to match the original web field contract.

The legacy `/api/mobile/login` and `/api/mobile/user_info` URLs now share the
canonical authentication/session implementation instead of maintaining a second
set of weaker checks.

## Native PDF exports

Report-card, challan and salary detail screens offer PDF preview, native print
and share. Certificate issuance also offers a PDF with a locally rendered QR.
The PDF uses Flask's authorized snapshot, including its original totals and
grading/payroll results; it is a structured native export, not an HTML WebView
or a duplicate calculation engine. Medical notes are excluded from the student
profile printed on academic exports. Fonts for Latin and Arabic-script text are
downloaded over HTTPS and cached by the printing package; initial preview needs
font connectivity. Font requests do not contain school records or sessions.

Success is a JSON object. Validation failures return 400/409, unavailable or
foreign records 404, authorization failures 403, expired sessions 401, and
database outages 503. Original browser validation messages become mobile
errors rather than success toasts following a redirect. Responses use
`Cache-Control: no-store`; credential fields and private storage paths are
removed recursively. Explicit downloaded copies use Android's system picker.

## Reused shared workflows

- Admin: account creation/editing/roles/status/password reset, enrollment from
  approved admissions, grade/section/subject creation, leave policy, attendance
  correction, audit, admission review/document decisions, student files.
- Principal: original academic/statistical dashboard, student leave decisions,
  school reports/document directory, analytics, parent communications.
- FA: teacher attendance, assignments/course loads, availability review,
  timetable setup/draft generation/publishing/manual slots, exams, leave.
- Finance: the original `fee_structure` and `student_fees` workflows, consented
  reminders, payroll settings/calculations/finalized slips and teacher leave.
  Mobile does not manufacture partial-payment records absent from the website.
- Teacher: assigned courses, first-period attendance, internal marks,
  assignments/material uploads/submission grading, availability, leave/salary.
- Student: personal courses, materials, attendance, assignments/homework,
  results/exams/timetable/fees, leave/attachments, previous records/library.
- Shared: notices, calendar, library issue/return, notifications, board batch
  creation/distribution/CSV preview/import/publication and certificate issuance.

The registry is the authoritative list of available actions. Original browser
role guards remain authoritative even when a role has several profiles.

## Deliberate backend extensions and corrections

1. Native homework authoring, grading, and protected homework attachments use
   the existing `homework`/`homework_submissions` tables. No teacher authoring
   route existed in the browser. Student browser homework reads these records.
2. A school-scoped teacher weekly timetable API fills a missing read endpoint.
3. Library issue/return inventory changes are now atomic; racing requests cannot
   issue the final copy twice or credit a return twice.
4. Academic analytics validates the school, class and assigned teacher subject.
   AI document lookups and conduct writes also enforce school ownership.
5. Migration `database/migrations/020_otp_hash_storage.sql` widens the old
   six-character MySQL OTP column to 64 characters through the separately
   approved `python -m database.migrate plan/apply` procedure. Worker startup
   never applies it: WSGI verifies a read-only contract and fails closed if
   missing. Plans inspect the current definition, never shrink wide storage and
   refuse unsafe attributes/stale approvals; existing records are preserved.
   `/health/ready` is the read-only schema/DB probe, unlike process liveness at
   `/health/live`. See `deployment/AZURE_DEPLOYMENT_CHECKLIST.md`.

Unsafe legacy API shortcuts for fees, documents, admissions review/creation,
payroll insertion, attendance/results writes, course/timetable writes, and
account mutations now return 410 with a v1 replacement path. These shortcuts
either used non-web tables or omitted important workflow checks. Legacy
whole-school academic reads reject students/teachers; use their scoped v1
modules. Browser form routes retain their URLs and presentation.

## AI

Native chat calls the existing `/ai/chat/send` JSON endpoint with CSRF/session
authentication. The existing assistant supports explanations, summaries,
practice quizzes and study plans through its prompt, and `material_id` grounds
document Q&A in an authorized uploaded note. All providers remain on Flask.
Live paid/provider calls and actual email/WhatsApp delivery require configured
services and were not executed as part of automated verification.

## Offline behavior

Live mode keeps an in-memory, session-scoped read cache. Transport failures may
show an explicitly dated read-only cached view. Authorization failures never
fall back to cache. There is no offline write queue, background sync engine,
or automatic conflict retry. Cache does not survive app termination.

`--dart-define=SCHOOLSYNC_DEMO_MODE=true` selects the separately labelled
original local demo. Demo and live identities/repositories are never mixed.
