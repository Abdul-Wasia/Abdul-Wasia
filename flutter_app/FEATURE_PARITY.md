# SchoolSync Flask-to-Flutter parity audit

Deployment-safe candidate note: feature workflows are unchanged; runtime startup
is now read-only/fail-closed and schema upgrades use the explicit guarded 020
procedure. Automated branch checks cannot deploy Production. See
`deployment/RELEASE_CANDIDATE.md` for current release evidence and remaining
owner approval/staging/device requirements.

## Current live implementation — 2026-12-03

Rechecked after `39f837e`: native public admissions and structured PDF exports
have been added, and deeper SQL tests now cover the admission-to-enrollment
lifecycle. Production `/api/auth/session` still returns 404, so deployment remains
a release blocker despite the reachable browser login page. See TEST_REPORT.md.

The production build now starts `LiveSchoolSyncApp`, not the historical SQLite
shell. All six active school roles retain their original Flask identifiers.
The native screens use an explicit server module/action schema over shared
browser business handlers. The default application does not use a WebView.

| Area | Current status | Verification / remaining gap |
|---|---|---|
| Authentication/session | Live implemented | CSRF bootstrap/rotation, secure cookie storage, recovery/OTP, single-account password reset, expiry/logout, role switch; real SQL recovery and Flutter client tests |
| Six dashboards | Live implemented | Every role catalog and all its top-level read modules exercised against disposable MySQL; native home/profile/navigation widget smoke tests; no device walkthrough |
| IT Admin | Live implemented, advanced parity partial | Users/create/edit/roles/password/status/enrollment; catalogs; admissions/intake/document decisions; leave policy; audited attendance correction; student documents/certificates and audit. Complex profile editors/individual document lifecycles still need tailored mobile coverage |
| Principal | Live implemented, advanced parity partial | Original statistics/attendance/academics dashboard, leave approvals, documents, analytics, parent communications. Rich dashboard interactions and all report variants need device verification |
| Faculty Advisor | Live implemented, advanced parity partial | Course assignment/loads, teacher attendance, availability review, timetable school setup/generate/publish/manual slots, exam schedule, students/reports/leaves. Complex per-day/multi-break editing and all timetable combinations remain unverified |
| Finance | Live implemented | Original fee structure/month-paid ledger, defaulters, payroll settings/calculations/slips, teacher-leave review; fee write checked in the same browser table. No invented partial-payment ledger; provider reminders and complete payroll lifecycle need integrated service/device testing |
| Teacher academics | Live implemented | Course scope, first-period attendance with half-day/note controls, assignments, material upload, grading, internal marks, timetable, availability, leave/salary; assignment submission/grading tested on real SQL. Device attendance walkthrough remains unverified |
| Homework | Live implemented with backend extension | Teacher authoring/grading and authorized file API added over original tables; original student browser/mobile submission remains shared. Real SQL tests cover submission, grade bounds and attachments |
| Student / applicant | Live implemented | Personal academic workflows plus separate native public application, private-code lookup and requested document correction screens. Real SQL tests cover application through enrollment and website visibility; Android picker walkthrough remains unverified |
| Library | Live implemented | Catalog/issue/return use original inventory with atomic updates; exhausted-copy and return behavior tested on real SQL; Android dialogs unverified |
| Documents/certificates | Live implemented, exact layout parity partial | Validated multipart bytes, protected downloads and system save picker; native structured PDF preview/print/share for report cards, challans, salary slips and issued certificates with QR. PDF bytes are tested; physical printing and exact browser print-layout matching remain unverified |
| Board results/distribution | Partial advanced parity | Native adapters/forms for batches, distribution, CSV preview/commit, publication and per-student marks exist. A populated real SQL fixture now verifies receipt, marks, publication, report-card visibility and handover; all CSV/error/bulk combinations and device forms remain unverified |
| Notices/calendar/notifications | Live implemented | Publication/lifecycle and read actions invoke browser handlers; notice write/browser consistency tested. Device navigation and every audience/date combination remain unverified |
| Parent communications | Partial | Native external WhatsApp message links plus original consent/reminder actions. No real provider delivery tested; no fabricated delivery history |
| AI assistant | Live implemented, external service unverified | Native academic chat, summary/quiz/study-plan prompting and authorized material Q&A call existing Flask AI. Keys stay on Flask; provider tests use mocks, not paid live calls |
| Offline | Explicitly separated | Live cache is memory-only/read-only on transport failures, cleared on account/role/school change. Late responses cannot restore a prior identity. Original mutable demo is an explicit build option, never a fallback |
| Platform administrator | Live implemented | Original platform schools/reports/activity, provisioning/access/status actions, explicit enter/return school context; context isolation integration-tested |

**Release state:** integrated source and a built debug APK, with backend
deployment and device acceptance still required. This is not a claim of 100%
web-template parity or production/device validation. See TEST_REPORT.md for
executed checks and API_INTEGRATION.md for endpoint and migration details.

## Historical baseline audit (before the live changes)

The remaining sections preserve the initial repository audit. Statements below
about disconnected SQLite or dormant API code describe that baseline and the
separately preserved offline demo, rather than the default live application.

## Live-integration baseline — 2026-12-03

The tables below describe the pre-integration application. Source inspection of
`main.dart`, `login_screen.dart`, `dashboard.dart`, every screen's repository
calls, `data_repository.dart`, `api_service.dart`, Flask route groups, security,
and schema identified these release blockers:

| Component | Actual baseline | Required integration |
|---|---|---|
| Startup/login | Opens/seeds SQLite; local-first authentication silently swallows API errors | Default HTTPS live mode; explicit separate demo; secure session and CSRF bootstrap |
| All six school roles | Native local screens; no live writes | Authenticated server role routing and shared browser business operations |
| Platform admin | Local provisioning; browser platform isolation exists | Preserve server platform context and explicit school switching |
| Recovery/OTP/role switch | Dormant client methods; no live UI | Native recovery steps and server-authorized role changes |
| Fees | API uses `fee_charges`/`fee_payments`; browser uses `student_fees`/`fee_structure` | Reuse browser finance operations; do not create competing ledgers |
| Documents | API uses `school_documents` and accepts device paths; browser uses protected course/student files | Actual multipart uploads and authorized binary downloads |
| Payroll/admissions | JSON shortcuts omit important browser lifecycle/calculation rules | Reuse original payroll calculations and admission review/enrollment |
| Attendance/results/timetable | Existing API school filters omit personal/course restrictions on reads | Reuse scoped web read/write handlers and test access denial |
| Notices/calendar/library | Useful local screens and existing server operations | Native views/forms over original server records |
| AI | Browser JSON endpoints exist; no native interface | Server-only provider keys, school-scoped document selection |
| Offline | Separate mutable demo, not a cache | Label demo explicitly; no live offline mutation fallback |

This audit does not claim full parity or device validation. The implementation
ledger and test report record the delivered subset and remaining gaps.

Audit refreshed during the current mobile parity pass. The Flask application
remains the reference. This is a static route/template/schema comparison plus
focused Flutter tests; it is **not** evidence that all web workflows have been
reproduced. A route or template is not considered implemented merely because
Flutter has a similarly named card.

## Status definitions

- **Implemented and tested**: user-facing workflow and data/permission path have
  automated or device-level end-to-end coverage.
- **Implemented but not fully tested**: core path exists, but an important role,
  failure, UI, or device path remains unverified.
- **Partially implemented**: only a subset is present, or the database logic
  exists without the corresponding working mobile workflow.
- **Missing**: no working Flutter equivalent.
- **Not applicable**: requires a web-only transport or an external service that
  this offline demo intentionally does not provide.

## Executive comparison

| Area | Status | Evidence / gap |
|---|---|---|
| Local authentication, salted password hashes, logout | Implemented but not fully tested | Local login is covered by database tests; app startup initializes no persisted Flutter user session, but process-restart and user-switch behavior have not been device-tested. `ApiService` includes OTP/recovery and role-switch endpoints, but they are not wired into the local login/profile UI. Platform-admin first-login password change is not enforced. |
| Platform Administrator | Partially implemented | Offline Platform Admin can provision schools with an initial IT Admin account and access expiry, extend access, activate/deactivate schools, inspect account/student/teacher counts, switch local school context, and edit/reset school accounts. Authentication enforces active status and expiry. Web-backed sync, forced first-login password change and complete platform activity/reporting remain gaps. |
| IT Admin, Principal, FA, GR Office, Teacher, Student, Finance dashboards | Partially implemented | Role-specific module catalogs route to dedicated screens for many workflows, but several web workflows remain partial and the local demo data is not synchronized with Flask. A module card alone is not proof of parity. |
| Role-specific tabs added in this pass | Partially implemented | IT Admin now has mobile entries for admissions, leave policy, attendance override, course documents, report cards, library, and certificates. Teacher now has an attendance register and a separate read-only student-leave view; Finance now has Announcements. These map to existing local screens where possible, but do not add Flask synchronization or missing document/PDF workflows. |
| School/account/student CRUD | Partially implemented | Platform Admin can provision and manage multiple local schools; account lists are school-scoped, status fields match the mobile UI, and account edits can update a name or reset a password. Full role editing, web-backed switching/sync, student-document workflows and shared-backend audit behavior remain gaps. |
| Admissions | Partially implemented | Local application/review/correction/enrollment transactions are tested. IT Admin can open/close local intake, and applications are blocked while closed. Public applicant lookup, uploaded admission documents, document review and full audit history remain missing. |
| Teacher, student and IT Admin attendance | Implemented but not fully tested | Teachers have a roster/status form constrained to their scheduled first-period class and subject; students have read-only personal history. IT Admin can override only existing records by class/date/subject, must provide a reason, and the record updates plus audit entry are atomic. Focused database tests cover authorization, existing-record-only behavior and audit details. FA/admin class controls use database-provided classes, saved marks are reloaded, and the date picker is persistent. No Android device walkthrough; web half-day duration and notes are not reproduced. |
| Leave policy and teacher/student leave views | Partially implemented | IT Admin can set the student FA threshold and permanent/contract teacher allowances; saved policy updates matching payroll profiles. Teacher has a separate read-only list of approved student leave for classes with a scheduled first period during the leave span; personal requests remain separate. FA thresholds are stored but are not yet wired to automated attendance-triggered leave creation; the existing leave-review permissions and full web workflow remain different. |
| Teacher attendance by FA | Implemented but not fully tested | FA has a dedicated school-scoped register with date selection and per-teacher status controls. Focused widget and database tests cover saving/review and school isolation. No Android device walkthrough or web-equivalent notes/principal notifications. |
| Course assignment and timetable | Partially implemented | Dedicated course, timetable and teacher-availability screens use local role-scoped operations. Automatic timetable draft generation/publishing, availability submissions, teacher profiles/reports and full web class/subject catalog behavior remain gaps. |
| Exam schedule and internal results | Implemented but not fully tested | A dedicated schedule screen now supports authorized scheduling and role-scoped viewing; internal results have a separate screen and database tests. No Android device walkthrough. Board marksheet import/distribution/publication and complete web grading/report-card behavior remain gaps. |
| Fees/payments | Partially implemented | Dedicated fee screens use local charges, partial payments and history. Web fee structure, reminders, defaulter workflows and printable challans are not fully reproduced. |
| Files/documents | Implemented but not fully tested | Teacher can pick actual local files, store bytes in app-private storage and assign course scope; students/authorized staff can open or save only permitted class materials. PDF, DOCX, PPTX and image extensions are accepted with basic signature checks. DB tests cover private byte persistence and school isolation; native picker/save/open behavior still needs device testing. Student verification, admission documents and web-shared file synchronization are missing. |
| Assignments/submissions/grading | Implemented but not fully tested | Dedicated mobile workflow creates class assignments, accepts private validated file/text submissions, permits updates until graded, and records teacher marks/feedback with role and school checks. Automated database coverage includes file access and grading; Android device flows remain unverified. |
| Homework | Implemented but not fully tested | Students can submit and update text/file work, reopen their own attachments, and teachers can review class submissions and open attachments. Role, class, school, and private-path checks are enforced. Automated coverage includes file access, resubmission, and migration; grading remains missing and native file picking/opening needs device testing. |
| Library circulation | Implemented but not fully tested | Native catalog and loan screens use school-scoped inventory and issue/return operations, including borrower filtering, overdue display and fines. Automated database coverage verifies availability and returns; Android device flows remain unverified. |
| Payroll, announcements, calendar, notifications, analytics, conduct, certificates | Partially implemented | Dedicated local screens/schema cover subsets; Finance can read school announcements and IT Admin can access certificate screens. Full web lifecycles, device-level role walkthroughs and shared-backend behavior are not established. |
| Shared Flask/Android data and offline sync | Partially implemented | A Flutter `ApiService` and Flask JSON API exist, but `main.dart` constructs `DataRepository(database)` without the API service; normal workflows still use a separate SQLite database/private file directory. There is no wired mutation sync, queue, conflict handling or shared-data test. |
| AI features | Not applicable to offline demo | Flask AI routes call external AI services; no offline model or configured mobile service exists. |

## Role navigation comparison

The comparison is against the Flask sidebar/role routes. Flutter's role cards
are the equivalent of web navigation links; the Home/Modules/Profile shell is
shared across mobile roles.

| Web role | Missing navigation identified | Mobile result |
|---|---|---|
| Platform Admin | No additional role-only tab identified in this pass | Existing school provisioning, lifecycle and context-switch cards remain; platform reports/activity are still partial. |
| IT Admin | Leave Management, Attendance Override, Admissions, Documents Center, Report Cards, Library, Certificates | Cards are now exposed. Leave policy and protected attendance override have dedicated workflows; other entries reuse existing local screens and still lack some web document/print actions. |
| Principal | No additional role-only tab identified in this pass | Existing role cards remain; leave review and principal-specific reporting are still partial. |
| FA | No additional role-only tab identified in this pass | Existing role cards remain; teacher profile/report and full leave workflows remain gaps. |
| GR Office | No additional role-only tab identified in this pass | Existing admissions, student/document, certificate and verification cards remain; web document upload/review is incomplete. |
| Teacher | Attendance Register and separate Student Leave Requests | Attendance Register is exposed; approved student leave for assigned classes has a separate read-only screen, without decision controls. |
| Student | No additional role-only tab identified in this pass | Existing student cards remain; web sync, public leave attachments and some print/result flows are partial. |
| Finance | Announcements / Notice Board | A read-only Announcements card is exposed; payroll, fee and teacher-leave workflows remain partial. |

## Flask route inventory

The current tree contains 234 route decorators across `routes/*.py` and
`app.py`, including a JSON API blueprint. The table summarizes the major
browser-facing groups; it is not an exhaustive listing of each API endpoint.
Unless a method is shown, Flask defaults to GET. The right column shows Flask's
declared role guard; role and school checks inside handlers still apply. Flutter
status refers to an actual workflow, not a matching module label.

| Flask blueprint / web routes | Flask access | Flutter status |
|---|---|---|
| `api_routes`: `/api/auth/*`, `/api/schools`, `/api/users`, `/api/grades`, `/api/sections`, `/api/subjects`, `/api/courses`, `/api/attendance`, `/api/timetable`, `/api/exam-results`, `/api/exam-schedule`, `/api/fees`, `/api/notifications`, `/api/admissions`, `/api/payroll`, `/api/library`, `/api/announcements`, `/api/documents`, `/api/certificates`, `/api/report-cards/*` | API login/session checks and handler-level role/school checks | `ApiService` has endpoint methods, but it is not injected by app startup and the local workflows do not call it. End-to-end login, authorization, file transfer and synchronization remain unverified. |
| `auth_routes`: `/login` (GET,POST), `/logout` (GET,POST), `/forgot-password` (GET,POST), `/verify-otp` (GET,POST), `/resend-otp` (POST), `/reset-password` (GET,POST), `/switch-role` (POST), `/profile`, `/change-password` (POST), `/api/mobile/login` (POST), `/api/mobile/user_info` | Public login/recovery; other routes require login | Partial: the active UI uses local login/logout/password operations; API endpoints for OTP/recovery and role switching exist in the dormant client but have no wired screen/session flow. Forced initial platform-admin password change remains missing. |
| `admin_routes`: `/dashboard`, `/leave-management` (GET,POST), `/users`, `/users/<id>/roles` (POST), `/users/<id>/edit` (POST), `/create-user` (POST), `/activate-student/<id>` (POST), `/toggle-user/<id>` (POST), `/reset-password/<id>` (POST), `/grades-sections`, `/academic-settings` (POST), `/create-grade` (POST), `/create-section` (POST), `/subjects`, `/create-subject` (POST), `/audit-log`, `/override-attendance` (GET,POST), `/api/students-by-section/<id>`, `/api/subjects-by-section/<id>`, `/schools`, `/schools/<id>`, `/platform/activity`, `/platform/reports`, `/schools/<id>/reports`, `/schools/<id>/reset-admin-password` (POST), `/schools/create` (POST), `/schools/<id>/extend-access` (POST), `/schools/toggle/<id>` (POST), `/schools/switch/<id>` | IT_Admin (with handler-level school/platform checks) | Partial: local provisioning, access expiry/extension, school activation, school-scoped account listing/edit/reset, local context switching, student/catalog screens and school overview are implemented. Leave policy and existing-record attendance override now have mobile screens and focused database tests. Full reports/activity, role editing and web document/print workflows remain gaps. |
| `admission_routes`: `/admission` (GET,POST), `/admission/status` (GET,POST), `/admission/status/view`, `/admission/corrections` (POST), `/admin/enrollment/admissions`, `/admin/enrollment/admissions/intake` (POST), `/admin/enrollment/admissions/<id>`, `/admin/enrollment/admissions/document/<id>`, `/admin/enrollment/admissions/<id>/document/<id>/review` (POST), `/admin/enrollment/admissions/<id>/review` (POST) | Public applicant status/intake; IT_Admin for staff review | Partial: local application lifecycle and an IT Admin intake toggle exist; public lookup, uploaded files/document review and full audit trail remain missing. |
| `fa_routes`: `/dashboard`, `/teacher-attendance` (GET,POST), `/assign-courses` (GET,POST), `/teacher-availability`, `/teacher-availability/<id>` (GET,POST), `/teachers/<id>/profile` (GET,POST), `/assign-courses/remove/<id>` (POST), `/timetable` (GET,POST), `/students`, `/reports`, `/exam-schedule` (GET,POST), `/leave-requests`, `/leave-requests/respond` (POST) | FA | Partial: teacher attendance, course assignment, timetable, exam schedule and teacher availability have local workflows. Teacher profile, reports and leave UI remain incomplete. |
| `teacher_routes`: `/dashboard`, `/availability` (GET,POST), `/course/<subject>/<section>`, `/course/<subject>/<section>/save-results` (POST), `/course/<subject>/<section>/save-attendance` (POST), `/course/<subject>/<section>/create-assignment` (POST), `/course/<subject>/<section>/upload-material` (POST), `/material-file/<id>`, `/pending-grading`, `/attendance` (GET,POST), `/submissions/<id>`, `/submission-file/<id>`, `/leave-requests`, `/my-leave` (GET,POST), `/my-leave/submit` (POST), `/my-salary`, `/my-salary/<month>`, `/leave-requests/respond` (POST), `/grade-submission` (POST) | Teacher | Partial: assignment creation/review/grading, first-period attendance, course materials and availability have local workflows; an attendance register and a separate read-only student-leave list are now exposed. Salary and complete leave behavior remain incomplete, and native file/device behavior needs device verification. |
| `student_routes`: `/dashboard`, `/attendance`, `/assignments`, `/submit/<id>` (POST), `/submission-file/<id>`, `/courses`, `/previous-records`, `/course/<id>`, `/results`, `/fees`, `/leave` (GET,POST), `/leave/<id>/attachment`, `/id-card`, `/exam-schedule`, `/timetable`, `/homework`, `/submit-homework/<id>` (POST) | Student, with specific attachment role list | Partial: student attendance history, assignments, homework submissions, course files, exam schedule, timetable, results and fees have local workflows; public leave attachments, published-board result records and online synchronization remain gaps. |
| `finance_routes`: `/dashboard`, `/fees`, `/fees/mark-paid` (POST), `/fees/set-structure` (POST), `/payroll`, `/payroll/slip/<teacher>/<month>`, `/teachers/<id>/payroll-settings` (POST), `/payroll/run` (POST), `/teacher-leaves`, `/teacher-leaves/<id>/review` (POST), `/teacher-leave/<id>/delete` (POST) | Finance | Partial: local fee ledger/payment and payroll screens exist; Finance now has a read-only Announcements tab. Full web payroll settings/runs/slips, teacher leave handling, fee reminders and challan generation remain incomplete. |
| `principal_routes`: `/dashboard`, `/leave-requests`, `/leave-requests/respond` (POST) | Principal | Partial: account/dashboard data exists; leave review and principal-specific analytics/approval workflows are incomplete. |
| `gr_routes`: `/dashboard`, `/register` (GET,POST), `/verify/<student>` (GET,POST), `/document/<id>`, `/upload-docs` | IT_Admin in Flask decorators | Partial: student account creation is available to authorized local roles, but GR document upload/verification and web's actual GR role route mapping are not equivalent. |
| `document_routes`: `/fee-challan/<student>`, `/report-card/<student>`, `/defaulters`, `/fee-reminders/<student>/consent` (POST), `/fee-reminders/send` (POST), `/documents`, `/documents/students/<student>` (GET,POST), `/documents/students/<student>/stream` (POST), `/documents/students/<student>/board-profile` (POST), `/documents/students/<student>/internal-roll` (POST), `/documents/students/<student>/previous-records/<record>/file`, `/documents/students/<student>/certificates/<certificate>/received` (POST), `/board-marksheets` (GET,POST), `/board-marksheets/<batch>`, `/board-marksheets/<batch>/results`, `/board-marksheets/<batch>/results/<student>` (GET,POST), `/board-marksheets/<batch>/results/publish` (POST), `/board-marksheets/<batch>/import` (GET,POST), `/board-marksheets/<batch>/distribution`, `/board-marksheets/<batch>/collect` (POST), `/certificate/<student>` (GET,POST), `/attendance-register`, `/student/<student>/conduct`, `/student/<student>/conduct/add` (POST), `/verify/certificate[/<certificate>]`, `/academic-analytics`, `/parent-communication` | Role-specific guards, from IT_Admin/FA/Finance/Principal/Teacher/Student | Partial: local screens/schema cover attendance registers, board-result subsets, certificates, conduct, analytics, document verification and parent communication. Web document uploads/verification, board import/distribution/publication, printable exports and full profiles remain incomplete. |
| `notice_routes`: `/`, `/create` (POST), `/toggle/<id>` (POST), `/delete/<id>` (POST), `/api/latest` | Login; create/toggle/delete for IT_Admin, Principal, FA | Partial: dedicated local announcements and notification screens/tables exist; confirm full publication lifecycle, audience rules and synchronization against Flask before claiming parity. |
| `calendar_routes`: `/`, `/create` (POST), `/delete/<id>` (POST), `/api/events` | Login; writes for IT_Admin, Principal, FA | Partial: a dedicated local calendar/event workflow exists; web API parity and device-level event lifecycle are not verified. |
| `library_routes`: `/`, `/add` (POST), `/issue` (POST), `/circulation`, `/return/<id>` (POST), `/my-books` | Login; catalog/circulation for IT_Admin, Principal, FA; student loans for Student | Implemented but not fully tested: offline catalog and loan screens provide scoped issue/return, availability and fine records; no device-level walkthrough or web-data sync. |
| `ai_routes`: `/summarizer`, `/summarize` (POST), `/quiz`, `/generate-quiz` (POST), `/chat`, `/chat/send` (POST), `/study-planner`, `/generate-plan` (POST), `/status`, `/generate-report` (POST), `/write-announcement` (POST) | Student/Teacher/Principal/FA/IT_Admin subsets | Not applicable in the offline build; requires configured external AI service. |
| `app.py`: `/notifications`, `/notifications/read/<id>` (POST), `/notifications/read-all` (POST), `/api/grades`, `/api/sections/<grade>`, `/api/subjects/<grade>`, `/export/attendance/<section>/<date>`, `/export/results/<student>`, `/` | Login/role guards vary; see handlers | Partial: local notification state and grade/section/subject catalogs exist; Flask API parity and CSV exports remain missing. |

## Template inventory

All 98 Flask templates were grouped below. They are server-rendered views and
are not embedded in Flutter; a native workflow must reproduce the relevant
forms, validation, actions, permissions and records.

| Template group | Templates (all files in the group) | Flutter status |
|---|---|---|
| Root | `base.html`, `profile.html` | Partial: native shell/profile, not full Flask settings/session behavior. |
| `admin/` | `account_created.html`, `audit_log.html`, `dashboard.html`, `grades_sections.html`, `leave_management.html`, `override_attendance.html`, `platform_activity.html`, `platform_reports.html`, `school_detail.html`, `school_report.html`, `schools.html`, `subjects.html`, `users.html` | Partial; mobile multi-school provisioning, expiry/activation, account edits, leave policy and an audited existing-record attendance override are present; full role editing, platform activity/reporting and web document/print behavior remain incomplete. |
| `admission/` | `base.html`, `confirmation.html`, `form.html`, `status.html`, `status_lookup.html` | Partial; local applications and intake control exist, but public lookup and document upload/review are absent. |
| `ai/` | `chat.html`, `quiz.html`, `study_plan.html`, `summarizer.html` | Not applicable offline. |
| `analytics/` | `academic.html` | Partial; local analytics screen exists, but web-equivalent exports and full reporting are not verified. |
| `auth/` | `forgot_password.html`, `login.html`, `logout.html`, `reset_password.html`, `verify_otp.html` | Partial; local login only. |
| `calendar/` | `index.html` | Partial. |
| `communication/` | `parents.html` | Partial; local parent-communication workflow exists, but web provider integration and delivery history parity are incomplete. |
| `documents/` | `attendance_register.html`, `board_distribution_register.html`, `board_marksheet_batch.html`, `board_marksheets.html`, `board_result_student.html`, `board_results.html`, `board_results_import.html`, `certificate_issue.html`, `index.html`, `student_conduct.html`, `student_profile.html` | Partial; local register, board-result, certificate, conduct and verification workflows cover subsets, but uploaded files, imports/distribution and printable exports remain incomplete. |
| `fa/` | `assign_courses.html`, `dashboard.html`, `defaulters.html`, `exam_schedule.html`, `leave_requests.html`, `reports.html`, `students.html`, `teacher_attendance.html`, `teacher_profile.html`, `timetable.html` | Partial. |
| `finance/` | `dashboard.html`, `fees.html`, `payroll.html`, `salary_slip.html`, `teacher_leave_requests.html` | Partial; local fees/payroll screens exist, but full web fee structures, payroll lifecycle and teacher-leave review remain incomplete. |
| `gr_office/` | `admission_detail.html`, `admissions.html`, `dashboard.html`, `register.html`, `upload_docs.html` | Partial. |
| `library/` | `circulation.html`, `index.html`, `my_books.html` | Implemented but not fully tested: native inventory and borrower loan views, issue/return actions, availability and fines; no Android device walkthrough yet. |
| `notices/` | `index.html` | Partial; local announcement management exists, but web lifecycle and online synchronization are unverified. |
| `principal/` | `dashboard.html`, `leave_requests.html` | Partial. |
| `print/` | `certificate.html`, `certificate_verify.html`, `certificate_verify_layout.html`, `fee_challan.html`, `report_card.html` | Missing print/PDF workflows. |
| `student/` | `assignments.html`, `attendance.html`, `course.html`, `courses.html`, `dashboard.html`, `exam_schedule.html`, `fees.html`, `homework.html`, `id_card.html`, `leave.html`, `pending.html`, `previous_records.html`, `results.html`, `timetable.html` | Partial: assignments, read-only attendance history, course files, exams, timetable, results and fees have dedicated workflows; some leave/document and board-result workflows remain incomplete. |
| `teacher/` | `attendance.html`, `course.html`, `dashboard.html`, `leave_requests.html`, `my_leave.html`, `my_salary.html`, `pending_grading.html`, `submissions.html` | Partial: assignment review/grading, first-period attendance, course files and availability have local workflows; leave and salary behavior remains incomplete. |
| `timetable/` | `availability_form.html`, `teacher_availability.html` | Partial; local availability editing/review exists, but web availability submissions and timetable generation/publishing remain incomplete. |

## Database and operation comparison

The Flutter SQLite schema currently has 46 tables, including the additive
workflow schema and the original local tables. The phone database is not a
cache or replica of the Flask/MySQL database.

**Flask tables:** `schools`, `school_leave_policies`, `users`, `user_roles`,
`activity_log`, `grades`, `sections`, `subjects`, `offices`, `it_admins`,
`gr_office`, `principals`, `fa`, `finance_office`, `teachers`, `students`,
`document_verification`, `labs`, `subject_teachers`, `class_requests`,
`timetable`, `school_timetable_days`, `school_timetable_periods`,
`school_timetable_breaks`, `school_timetable_day_period_counts`,
`timetable_course_loads`, `teacher_availability`,
`teacher_availability_submissions`, `timetable_generation_drafts`,
`timetable_draft_slots`, `timetable_draft_unplaced`, `attendance`,
`teacher_attendance`, `substitutions`, `assignments`, `assignment_sections`,
`submissions`, `homework`, `homework_submissions`, `results`, `notifications`,
`announcements`, `fee_structure`, `student_fees`, `teacher_payroll_profiles`,
`teacher_leave_requests`, `payroll_runs`, `payroll_items`, `otp_codes`,
`school_events`, `student_conduct_logs`, `student_certificates`,
`student_certificate_receipts`, `student_previous_academic_records`,
`board_marksheet_batches`, `board_marksheet_receipts`,
`board_result_publications`, `board_result_candidates`,
`board_result_entries`, `student_academic_roll_records`,
`parent_whatsapp_consents`, `whatsapp_fee_reminders`, `library_books`,
`library_issues`.

**Flutter core tables:** `platform_administrators`, `schools`, `users`,
`student_profiles`, `teacher_profiles`, `school_records`,
`attendance_entries`, `teacher_attendance_entries`, `school_documents`,
`admission_applications`, `timetable_settings`, `timetable_entries`,
`fee_charges`, `fee_payments`, `course_assignments`, `exam_results`,
`exam_schedule`.

The additive schema also includes local admission intake, grades, sections,
subjects, announcements, calendar events, notifications/read state,
assignments/submissions, homework/submissions, leave requests, library
circulation, payroll, certificates, conduct, document verification, board
results, parent communications, activity logs, teacher availability, fee
structures and previous academic records.

Workflow-level coverage in Flutter tests currently includes password hashing
and login, school isolation, account creation, admissions review/enrollment,
teacher and student attendance DB operations, teacher-file persistence,
course assignment, timetable conflicts, exam scheduling/results, fee balances
and payments, assignment file submissions/grading, homework file submissions,
review access and resubmission, library issue/return/availability, and a
version-5-to-version-15 migration. Focused widget tests now cover the
admissions intake controls and student/teacher/FA attendance screens. These are isolated
`sqflite_common_ffi` tests, not Android UI/device tests. Payroll, catalog CRUD,
some document-verification and board-result subflows, full reports/exports and
online synchronization remain incomplete despite local schema/screens for
related workflow subsets.

## Immediate action order

1. Device-test attendance, admissions, exam, availability and course-material screens, including first-period access and file-picker actions.
2. Complete multi-school Platform Admin provisioning and school access lifecycle.
3. Implement public admissions documents/review and complete board-result,
   report-card, fee/payroll, leave and export workflows.
4. Wire and test the existing API client deliberately. Do not label local
   SQLite as synced; verify authentication, tenant checks, mutations and file
   transfers against a test Flask database before enabling connected mode.
