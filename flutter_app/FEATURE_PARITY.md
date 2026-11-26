# SchoolSync Flask-to-Flutter parity audit

Audit snapshot: 2026-11-24. The Flask application is the reference. This is a
static route/template/schema comparison plus the current Flutter database tests;
it is **not** evidence that all web workflows have been reproduced. A route or
template is not considered implemented merely because Flutter has a similarly
named card.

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
| Local authentication, salted password hashes, logout | Implemented but not fully tested | Local login is covered by database tests; app startup initializes no persisted Flutter user session, but process-restart and user-switch behavior have not been device-tested. Platform-admin first-login password change is not enforced. |
| Platform Administrator | Partially implemented | A dedicated local module menu exposes platform school/account/student screens, and school CRUD methods exist. Forced first-login password change and platform reporting/activity remain missing. |
| IT Admin, Principal, FA, GR Office, Teacher, Student, Finance dashboards | Partially implemented | Accounts exist in demo data, but most cards route to generic `RecordsPage`; role-specific menus are not proof of working workflows. |
| School/account/student CRUD | Implemented but not fully tested | Local database methods and dedicated screens exist. No device-level role walkthrough; web role assignment, catalogs, edits, expiry and audit features are not all represented. |
| Admissions | Partially implemented | Local application/review/correction/enrollment transactions are tested. Web admission documents, document review, intake controls and audit history are missing from the current UI/schema. |
| Teacher and student attendance | Implemented but not fully tested | Teacher has a dedicated roster/status form; student has a personal attendance history. SQLite enforces role, school, assigned class, current date, first-period timetable assignment, roster membership and upsert uniqueness. Isolated DB tests cover updates, cross-class rejection and a non-first-period rejection. No Android device walkthrough; web half-day duration and notes are not reproduced. |
| Teacher attendance by FA | Implemented but not fully tested | FA has a dedicated school-scoped register with required per-teacher status selection and DB upsert/isolation tests. No Android device walkthrough or web-equivalent notes/principal notifications. |
| Course assignment and timetable | Partially implemented | Local course and timetable tables/API and DB tests exist. Current dashboard has no dedicated screen routing; web class/subject catalogs, availability review, automatic draft generation, publishing and detailed day-period rules are absent. |
| Exam schedule and internal results | Implemented but not fully tested | Local v11 schema/APIs, role-specific schedule/result forms, seed records and DB tests exist. UI has compile/build validation but no device walkthrough. Board marksheets, imports, publication, grading policy and report cards are missing. |
| Fees/payments | Partially implemented | Local charges, partial payments and history are tested. Current dashboard does not route to a dedicated fee screen; fee structure, fee reminders, defaulter reporting and printable challans are missing. |
| Files/documents | Implemented but not fully tested | Teacher can pick actual local files, store bytes in app-private storage and assign course scope; students/authorized staff can open or save only permitted class materials. PDF, DOCX, PPTX and image extensions are accepted with basic signature checks. DB tests cover private byte persistence and school isolation; native picker/save/open behavior still needs device testing. Student verification, admission documents and web-shared file synchronization are missing. |
| Assignments/submissions/grading | Implemented but not fully tested | Dedicated mobile workflow creates class assignments, accepts private validated file/text submissions, permits updates until graded, and records teacher marks/feedback with role and school checks. Automated database coverage includes file access and grading; Android device flows remain unverified. |
| Homework | Implemented but not fully tested | Students can submit and update text/file work, reopen their own attachments, and teachers can review class submissions and open attachments. Role, class, school, and private-path checks are enforced. Automated coverage includes file access, resubmission, and migration; grading remains missing and native file picking/opening needs device testing. |
| Library circulation | Implemented but not fully tested | Native catalog and loan screens use school-scoped inventory and issue/return operations, including borrower filtering, overdue display and fines. Automated database coverage verifies availability and returns; Android device flows remain unverified. |
| Payroll, announcements, calendar, notifications, analytics, conduct, certificates | Missing or partial | Several areas still use generic records or lack complete workflows: payroll runs, notice publication/read state, full event behavior, analytics, and end-to-end conduct/certificate coverage. |
| Shared Flask/Android data and offline sync | Missing | Flutter uses a separate SQLite database and private file directory. Flask's `/api/mobile/login` and `/api/mobile/user_info` use server session cookies and are not a complete mobile data API. There is no Flutter API client, token/session lifecycle, sync queue, conflict handling or shared-data test. |
| AI features | Not applicable to offline demo | Flask AI routes call external AI services; no offline model or configured mobile service exists. |

## Flask route inventory

All paths below were enumerated from `routes/*.py` and `app.py` (184 route
decorators). Unless a method is shown, Flask defaults to GET. The right column
shows Flask's declared role guard; role and school checks inside handlers still
apply. Flutter status refers to an actual workflow, not a matching module label.

| Flask blueprint / web routes | Flask access | Flutter status |
|---|---|---|
| `auth_routes`: `/login` (GET,POST), `/logout` (GET,POST), `/forgot-password` (GET,POST), `/verify-otp` (GET,POST), `/resend-otp` (POST), `/reset-password` (GET,POST), `/switch-role` (POST), `/profile`, `/change-password` (POST), `/api/mobile/login` (POST), `/api/mobile/user_info` | Public login/recovery; other routes require login | Partial: local login/logout/password change only. No OTP/recovery, multi-role switching, web cookie API client or forced initial platform-admin password change. |
| `admin_routes`: `/dashboard`, `/leave-management` (GET,POST), `/users`, `/users/<id>/roles` (POST), `/users/<id>/edit` (POST), `/create-user` (POST), `/activate-student/<id>` (POST), `/toggle-user/<id>` (POST), `/reset-password/<id>` (POST), `/grades-sections`, `/academic-settings` (POST), `/create-grade` (POST), `/create-section` (POST), `/subjects`, `/create-subject` (POST), `/audit-log`, `/override-attendance` (GET,POST), `/api/students-by-section/<id>`, `/api/subjects-by-section/<id>`, `/schools`, `/schools/<id>`, `/platform/activity`, `/platform/reports`, `/schools/<id>/reports`, `/schools/<id>/reset-admin-password` (POST), `/schools/create` (POST), `/schools/<id>/extend-access` (POST), `/schools/toggle/<id>` (POST), `/schools/switch/<id>` | IT_Admin (with handler-level school/platform checks) | Partial: local school/account/student screens and methods exist; grades/sections/subjects, audit, access expiry, full reporting and attendance override are missing. |
| `admission_routes`: `/admission` (GET,POST), `/admission/status` (GET,POST), `/admission/status/view`, `/admission/corrections` (POST), `/admin/enrollment/admissions`, `/admin/enrollment/admissions/intake` (POST), `/admin/enrollment/admissions/<id>`, `/admin/enrollment/admissions/document/<id>`, `/admin/enrollment/admissions/<id>/document/<id>/review` (POST), `/admin/enrollment/admissions/<id>/review` (POST) | Public applicant status/intake; IT_Admin for staff review | Partial: local application lifecycle exists; public lookup, uploaded files/document review, intake and audit trail are missing. |
| `fa_routes`: `/dashboard`, `/teacher-attendance` (GET,POST), `/assign-courses` (GET,POST), `/teacher-availability`, `/teacher-availability/<id>` (GET,POST), `/teachers/<id>/profile` (GET,POST), `/assign-courses/remove/<id>` (POST), `/timetable` (GET,POST), `/students`, `/reports`, `/exam-schedule` (GET,POST), `/leave-requests`, `/leave-requests/respond` (POST) | FA | Partial: teacher attendance, course assignments, timetable, exams and admissions have dedicated/local workflows or tested SQLite operations. Availability/profile/reports/leave UI is missing. |
| `teacher_routes`: `/dashboard`, `/availability` (GET,POST), `/course/<subject>/<section>`, `/course/<subject>/<section>/save-results` (POST), `/course/<subject>/<section>/save-attendance` (POST), `/course/<subject>/<section>/create-assignment` (POST), `/course/<subject>/<section>/upload-material` (POST), `/material-file/<id>`, `/pending-grading`, `/attendance` (GET,POST), `/submissions/<id>`, `/submission-file/<id>`, `/leave-requests`, `/my-leave` (GET,POST), `/my-leave/submit` (POST), `/my-salary`, `/my-salary/<month>`, `/leave-requests/respond` (POST), `/grade-submission` (POST) | Teacher | Partial: assignment creation/review/grading, attendance, and material upload/open/save have local workflows; availability, leave and salary remain incomplete, and device-level behavior is unverified. |
| `student_routes`: `/dashboard`, `/attendance`, `/assignments`, `/submit/<id>` (POST), `/submission-file/<id>`, `/courses`, `/previous-records`, `/course/<id>`, `/results`, `/fees`, `/leave` (GET,POST), `/leave/<id>/attachment`, `/id-card`, `/exam-schedule`, `/timetable`, `/homework`, `/submit-homework/<id>` (POST) | Student, with specific attachment role list | Partial: assignment text/file submissions and graded results are supported; homework text/file submissions are supported locally, while leave attachments, previous records, ID card and report card remain incomplete. |
| `finance_routes`: `/dashboard`, `/fees`, `/fees/mark-paid` (POST), `/fees/set-structure` (POST), `/payroll`, `/payroll/slip/<teacher>/<month>`, `/teachers/<id>/payroll-settings` (POST), `/payroll/run` (POST), `/teacher-leaves`, `/teacher-leaves/<id>/review` (POST), `/teacher-leave/<id>/delete` (POST) | Finance | Partial: local fee ledger/payment methods are tested; payroll, teacher leave handling, fee structure/reminders and dedicated finance UI are missing. |
| `principal_routes`: `/dashboard`, `/leave-requests`, `/leave-requests/respond` (POST) | Principal | Partial: account/dashboard data exists; leave review and principal-specific analytics/approval workflows are incomplete. |
| `gr_routes`: `/dashboard`, `/register` (GET,POST), `/verify/<student>` (GET,POST), `/document/<id>`, `/upload-docs` | IT_Admin in Flask decorators | Partial: student account creation is available to authorized local roles, but GR document upload/verification and web's actual GR role route mapping are not equivalent. |
| `document_routes`: `/fee-challan/<student>`, `/report-card/<student>`, `/defaulters`, `/fee-reminders/<student>/consent` (POST), `/fee-reminders/send` (POST), `/documents`, `/documents/students/<student>` (GET,POST), `/documents/students/<student>/stream` (POST), `/documents/students/<student>/board-profile` (POST), `/documents/students/<student>/internal-roll` (POST), `/documents/students/<student>/previous-records/<record>/file`, `/documents/students/<student>/certificates/<certificate>/received` (POST), `/board-marksheets` (GET,POST), `/board-marksheets/<batch>`, `/board-marksheets/<batch>/results`, `/board-marksheets/<batch>/results/<student>` (GET,POST), `/board-marksheets/<batch>/results/publish` (POST), `/board-marksheets/<batch>/import` (GET,POST), `/board-marksheets/<batch>/distribution`, `/board-marksheets/<batch>/collect` (POST), `/certificate/<student>` (GET,POST), `/attendance-register`, `/student/<student>/conduct`, `/student/<student>/conduct/add` (POST), `/verify/certificate[/<certificate>]`, `/academic-analytics`, `/parent-communication` | Role-specific guards, from IT_Admin/FA/Finance/Principal/Teacher/Student | Partial: local teacher materials only; document verification, board results, report cards, certificates, exports, conduct, analytics and communication are missing. |
| `notice_routes`: `/`, `/create` (POST), `/toggle/<id>` (POST), `/delete/<id>` (POST), `/api/latest` | Login; create/toggle/delete for IT_Admin, Principal, FA | Partial: generic announcement records only; no read/publish/toggle/delete lifecycle. |
| `calendar_routes`: `/`, `/create` (POST), `/delete/<id>` (POST), `/api/events` | Login; writes for IT_Admin, Principal, FA | Partial: generic records only; no date/event model or API. |
| `library_routes`: `/`, `/add` (POST), `/issue` (POST), `/circulation`, `/return/<id>` (POST), `/my-books` | Login; catalog/circulation for IT_Admin, Principal, FA; student loans for Student | Implemented but not fully tested: offline catalog and loan screens provide scoped issue/return, availability and fine records; no device-level walkthrough or web-data sync. |
| `ai_routes`: `/summarizer`, `/summarize` (POST), `/quiz`, `/generate-quiz` (POST), `/chat`, `/chat/send` (POST), `/study-planner`, `/generate-plan` (POST), `/status`, `/generate-report` (POST), `/write-announcement` (POST) | Student/Teacher/Principal/FA/IT_Admin subsets | Not applicable in the offline build; requires configured external AI service. |
| `app.py`: `/notifications`, `/notifications/read/<id>` (POST), `/notifications/read-all` (POST), `/api/grades`, `/api/sections/<grade>`, `/api/subjects/<grade>`, `/export/attendance/<section>/<date>`, `/export/results/<student>`, `/` | Login/role guards vary; see handlers | Partial: generic local notices only. No notification read state, catalogs, or CSV exports. |

## Template inventory

All 98 Flask templates were grouped below. They are server-rendered views and
are not embedded in Flutter; a native workflow must reproduce the relevant
forms, validation, actions, permissions and records.

| Template group | Templates (all files in the group) | Flutter status |
|---|---|---|
| Root | `base.html`, `profile.html` | Partial: native shell/profile, not full Flask settings/session behavior. |
| `admin/` | `account_created.html`, `audit_log.html`, `dashboard.html`, `grades_sections.html`, `leave_management.html`, `override_attendance.html`, `platform_activity.html`, `platform_reports.html`, `school_detail.html`, `school_report.html`, `schools.html`, `subjects.html`, `users.html` | Partial. |
| `admission/` | `base.html`, `confirmation.html`, `form.html`, `status.html`, `status_lookup.html` | Partial; document upload/public lookup absent. |
| `ai/` | `chat.html`, `quiz.html`, `study_plan.html`, `summarizer.html` | Not applicable offline. |
| `analytics/` | `academic.html` | Missing. |
| `auth/` | `forgot_password.html`, `login.html`, `logout.html`, `reset_password.html`, `verify_otp.html` | Partial; local login only. |
| `calendar/` | `index.html` | Partial. |
| `communication/` | `parents.html` | Missing. |
| `documents/` | `attendance_register.html`, `board_distribution_register.html`, `board_marksheet_batch.html`, `board_marksheets.html`, `board_result_student.html`, `board_results.html`, `board_results_import.html`, `certificate_issue.html`, `index.html`, `student_conduct.html`, `student_profile.html` | Partial; course files only. |
| `fa/` | `assign_courses.html`, `dashboard.html`, `defaulters.html`, `exam_schedule.html`, `leave_requests.html`, `reports.html`, `students.html`, `teacher_attendance.html`, `teacher_profile.html`, `timetable.html` | Partial. |
| `finance/` | `dashboard.html`, `fees.html`, `payroll.html`, `salary_slip.html`, `teacher_leave_requests.html` | Partial; fees only at DB layer. |
| `gr_office/` | `admission_detail.html`, `admissions.html`, `dashboard.html`, `register.html`, `upload_docs.html` | Partial. |
| `library/` | `circulation.html`, `index.html`, `my_books.html` | Implemented but not fully tested: native inventory and borrower loan views, issue/return actions, availability and fines; no Android device walkthrough yet. |
| `notices/` | `index.html` | Partial. |
| `principal/` | `dashboard.html`, `leave_requests.html` | Partial. |
| `print/` | `certificate.html`, `certificate_verify.html`, `certificate_verify_layout.html`, `fee_challan.html`, `report_card.html` | Missing print/PDF workflows. |
| `student/` | `assignments.html`, `attendance.html`, `course.html`, `courses.html`, `dashboard.html`, `exam_schedule.html`, `fees.html`, `homework.html`, `id_card.html`, `leave.html`, `pending.html`, `previous_records.html`, `results.html`, `timetable.html` | Partial: assignments, attendance, course files, results and fees have dedicated workflows; other pages still need parity work. |
| `teacher/` | `attendance.html`, `course.html`, `dashboard.html`, `leave_requests.html`, `my_leave.html`, `my_salary.html`, `pending_grading.html`, `submissions.html` | Partial: assignment review/grading, attendance and course files have dedicated workflows; leave, salary and some course workflows remain incomplete. |
| `timetable/` | `availability_form.html`, `teacher_availability.html` | Partial; availability workflow missing. |

## Database and operation comparison

The Flask schema has 64 tables; the Flutter SQLite schema has 17. The phone
database is not a cache or replica of MySQL.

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

**Flutter tables:** `platform_administrators`, `schools`, `users`,
`student_profiles`, `teacher_profiles`, `school_records`,
`attendance_entries`, `teacher_attendance_entries`, `school_documents`,
`admission_applications`, `timetable_settings`, `timetable_entries`,
`fee_charges`, `fee_payments`, `course_assignments`, `exam_results`,
`exam_schedule`.

Workflow-level coverage in Flutter tests currently includes password hashing
and login, school isolation, account creation, admissions review/enrollment,
teacher and student attendance DB operations, teacher-file persistence,
course assignment, timetable conflicts, exam scheduling/results, fee balances
and payments, assignment file submissions/grading, homework file submissions,
review access and resubmission, library issue/return/availability, and a
version-5-to-current migration. These are isolated
`sqflite_common_ffi` tests, not Android UI/device tests. Payroll, catalog CRUD,
document verification, notices,
calendar, reports/exports and online synchronization have no equivalent schema
or tested mobile operation.

## Immediate action order

1. Device-test the new attendance and course-material screens, including first-period access and file-picker actions.
2. Implement student document review for GR Office and strengthen offline document verification.
3. Continue by workflow family through admissions documents, assignments,
   timetable availability/publishing, board results/report cards, fees/payroll,
   announcements/notifications and analytics.
4. Design shared-backend APIs separately. Do not label local SQLite as synced;
   verify authentication, tenant checks, mutations and file transfers against a
   test Flask database before enabling connected mode.
