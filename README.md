# SchoolSync

For PostgreSQL on the existing Azure Python 3.11 site, see [Azure / Neon setup, data migration and rollback](project_archive/docs/AZURE_NEON.md). MySQL remains the default backend.

For the shared web/Android trial, see the [hosted demo setup](project_archive/docs/HOSTED_DEMO.md), including isolated synthetic schools, persistent uploads and the APK build.

SchoolSync is a full-featured school management system built with Flask, designed for managing academic operations, student records, attendance, assignments, fees, admissions, and communication in one place.

This project is a complete ERP-style solution for schools, with role-based dashboards and automation to simplify administrative workflows.

## Built By

Abdul Wasia  
BE Computer Systems Engineering  
Spring 2026

## Project Overview

SchoolSync helps schools manage:

- Student information and academic records
- Teacher and subject management
- Attendance tracking and teacher/student panels
- Assignment and submission handling
- Fees and finance-related records
- Admission workflow and document review
- Notifications, feedback, and audit actions
- AI-powered academic assistant for course materials

## Features

### Core Management Features
- Multi-role dashboard system for Admin, Finance, Teacher, Principal, and Student, with Enrollment inside Admin
- Role-based access control and session-based authentication
- MySQL-backed data model with relational tables
- Student and teacher profile management
- Course and subject mapping
- Attendance tracking with lock rules and admin override support
- Assignment upload, review, and submission system
- Fee structure and student fee tracking
- Leave application workflow
- Exam schedule management
- Notification system for different roles
- Audit logging for sensitive actions
- Digital Notice Board & Circulars Hub with priority alerts (Urgent/High/Normal)
- Academic Calendar & School Events/Holidays Planner
- Official Student Certificate Generator (Bonafide, Character, Transfer & Leaving Certificates)
- Class Monthly Attendance Register (Master Sheet 1–31 grid with summary statistics)
- Student Emergency Contact & Medical Health Profile tracking
- Student Conduct, Commendations, and Pastoral Incident Log
- School Library & Resource Center: book catalog, shelf tracking, book circulation desk, overdue tracking, and automated late fines
- Official Certificate Public Verification: tamper-proof online verification portal with scannable dynamic QR codes on printed certificates
- Class Academic Performance Analytics: class score averages, pass rates, letter grade distribution charts, and at-risk student intervention detection
- Centralized Parent & Guardian Communication Hub: 1-click templated WhatsApp notifications (absenteeism, fee reminders, commendations, warnings) without requiring parent login accounts

### Admissions Portal
- Public admission form for applicants
- School Admin Enrollment review and approval flow
- Document version tracking and status updates
- One-time access code and reference-based applicant tracking
- Student enrollment and account creation workflow

### AI Assistant
- Smart assistant for Q&A based on teacher-uploaded course materials
- Supports searchable PDF, DOCX, PPTX, TXT, Markdown, and CSV files
- Helps students and teachers find information quickly from uploaded notes and resources

## Tech Stack

| Layer | Technology |
| --- | --- |
| Backend | Python Flask |
| Database | MySQL |
| Frontend | HTML, CSS, JavaScript, Jinja2 |
| Authentication | Session-based auth + bcrypt |
| File Handling | Flask uploads, PDF/DOCX/PPTX parsing |
| AI Integration | Groq / Gemini / OpenRouter / Claude API support |

## Flutter Android Offline Demo

The Flutter Android client is a standalone offline demonstration for the
**Demo school only**. It uses a
private SQLite database on the phone and does not require the Flask server,
laptop, domain, or network for offline use. The current offline Android build
omits Internet permission, so the optional **Connect** screen cannot reach a
server. The login screen's
**Demo Accounts** section lists sample IDs for IT Admin, Principal, GR Office,
Faculty Advisor, Teacher, Student, and Finance for the Demo school. The sample
password is `Demo123!`.

The offline client supports locally scoped schools and accounts and provides
role-specific access to student records, attendance, results, fees, timetables,
assignments, leave, announcements, documents, and notifications. This is a
separate demonstration dataset; it does not synchronize with Flask and should
not be used for real student or payment records. It does not yet reproduce all
web workflows or include hosted authentication and document-file storage.

Build the installable APK from the Flutter project with Flutter, JDK 17, and
Android SDK platform/build tools:

```powershell
cd flutter_app
flutter pub get
flutter build apk --release
```

The APK is written to
`flutter_app/build/app/outputs/flutter-apk/app-release.apk`. The current
release build uses the local Android debug signing key for sideload
demonstrations; configure a private production signing key before publishing.
The older native Android implementation remains in `android/`.

`project_archive/` holds historical helper scripts, supporting documents, APK
copies, and SQL snapshots. Runtime and deployment files remain at the repository
root.

## Project Structure

```text
SchoolSync/
├── app.py
├── config.py
├── requirements.txt
├── README.md
├── .env.example
├── database/
│   ├── schema.sql
│   └── migrations/
├── routes/
│   ├── auth_routes.py
│   ├── admin_routes.py
│   ├── fa_routes.py
│   ├── teacher_routes.py
│   ├── student_routes.py
│   ├── principal_routes.py
│   ├── gr_routes.py
│   ├── admission_routes.py
│   ├── library_routes.py
│   ├── document_routes.py
│   └── ai_routes.py
├── security/
├── static/
├── templates/
├── instance/
├── tests/
└── project_archive/
    ├── scripts/
    ├── docs/
    ├── apk/
    └── database_backups/
```

## Requirements

Before running the project, install:

- Python 3.10+
- MySQL Server
- Virtual environment (recommended)

## Setup Instructions

1. Clone the repository

```bash
git clone https://github.com/Abdul-Wasia/SchoolSync.git
cd SchoolSync
```

2. Create and activate a virtual environment

```bash
python -m venv venv
venv\Scripts\activate
```

3. Install dependencies

```bash
pip install -r requirements.txt
```

4. Create environment file

Copy `.env.example` to `.env` and update values:

```bash
copy .env.example .env
```

Example configuration:

```env
SECRET_KEY=your_secure_secret_key
DEBUG=True
DB_HOST=localhost
DB_USER=root
DB_PASSWORD=your_mysql_password
DB_NAME=SchoolSync
GROQ_API_KEY=
GEMINI_API_KEY=
OPENROUTER_API_KEY=
CLAUDE_API_KEY=
```

Important:
- For local development, keep `DEBUG=True`.
- For production, set `DEBUG=False` and use a strong secret key.
- For Android phones on Wi-Fi, use the separate LAN setup below with `DEBUG=False`.
- Add at least one AI provider key to enable course material AI assistant features.

5. Create the MySQL database

```sql
CREATE DATABASE SchoolSync;
```

6. Run the application

```bash
python app.py
```

Then open:

```text
http://localhost:5000
```

### Connect the lightweight Android app over Wi-Fi

The lightweight native Android app opens the complete live web application in
its built-in browser and is packaged as
`android/app/build/outputs/apk/release/app-release.apk` (under 5 MB).
For a simple setup, double-click `downloads/Start-SchoolSync-WiFi.bat` on the
computer and keep its window open. It starts the server and prints the Wi-Fi
address to use. The phone and computer must be on the same trusted Wi-Fi.
The app opens to a server-address box and **Connect** button.
For this development machine the address is `http://10.102.131.164:5000`.
Do not use `http://127.0.0.1:5000` or `localhost` on the phone: those addresses
refer to the phone itself, not the computer.

On Windows, run `ipconfig` and note the computer's **Wireless LAN adapter Wi-Fi**
IPv4 address. Then start the web server in PowerShell, replacing the example IP:

```powershell
$env:DEBUG = 'false'
$env:SCHOOLSYNC_LAN_MODE = 'true'
$env:SCHOOLSYNC_LAN_HOST = '192.168.1.25'
python app.py
```

In the Android app, enter `http://192.168.1.25:5000` using that same IP and tap
**Connect**. If
Windows Firewall prompts, allow Python on **Private networks only**. The server
requires the existing secure `SECRET_KEY` configuration and a working database.
The app validates plain HTTP addresses as private IPv4 addresses; avoid using
this development connection on public Wi-Fi.

7. Load demo data (optional)

The project ships with a repeatable seeder that fills the database with a realistic
school: 8 sections across Grades 6–11, 48 students, 16 subject teachers, 46 subjects,
a Monday–Saturday timetable, attendance history, results, fees and announcements.

```bash
python -m database.seed_demo_data
```

The script is idempotent: it reuses existing rows, refreshes the demo timetable and
attendance, and can be run again at any time without creating duplicates. It also
re-aligns attendance rows with the current subject–teacher mapping so dashboard totals
always match per-course totals.

### Demo Accounts

| Role | Username | Password |
| --- | --- | --- |
| Principal | `principal` | `prin123` |
| Finance | `finance_user` | `finance123` |
| Faculty Advisor | `fa_user` | `fa123` |
| IT Admin | `admin` | `admin123` |
| Teachers | `teacher1` … `teacher16` | `teach123` |
| Students | `student1` … `student48` | `stud123` |

The Finance demo account is provisioned automatically when an active `DEMO` school
exists and the account has not already been created.

Each teacher is assigned the subjects and sections they actually teach, so their
dashboard shows the matching classes, timetable and attendance. Student accounts are
spread across all eight sections.

## Deploying

### PythonAnywhere

SchoolSync is a Flask application and can run on PythonAnywhere using its WSGI
configuration. The existing `requirements.txt` contains the app dependencies;
PythonAnywhere runs the Flask app through WSGI, so `waitress` is not used there.

1. Push the project to GitHub. In a PythonAnywhere **Bash console**, clone it:

   ```bash
   git clone https://github.com/Abdul-Wasia/SchoolSync.git
   ```

2. Create a virtual environment using a Python version supported by your
   PythonAnywhere account, then install the requirements:

   ```bash
   mkvirtualenv --python=/usr/bin/python3.10 schoolsync-venv
   cd ~/SchoolSync
   pip install -r requirements.txt
   ```

   If Python 3.10 is not available for your account, use another supported
   version and select that same version when creating the web app.

3. In the PythonAnywhere **Databases** tab, create a MySQL database. Record the
   database host, username, password, and full database name shown there. From
   the Bash console, go to `~/SchoolSync` and import the table definitions:

   ```bash
   cd ~/SchoolSync
   sed '/^DROP DATABASE IF EXISTS `SchoolSync`;/d; /^CREATE DATABASE `SchoolSync` /d; /^USE `SchoolSync`;/d' database/schema.sql | mysql -h YOUR_HOST -u YOUR_USERNAME -p 'YOUR_FULL_DATABASE_NAME'
   ```

   Replace the placeholders with the values from the Databases tab; enter the
   database password when prompted. The command intentionally omits the
   database-level `DROP`, `CREATE`, and `USE` statements in `schema.sql`.

4. Create `~/SchoolSync/.env` from `.env.example` (for example, run
   `cp .env.example .env` from the project directory) and set production values:
   `DEBUG=False`, a unique secret key of at least 32 characters, and the four
   database settings (`DB_HOST`, `DB_USER`, `DB_PASSWORD`, `DB_NAME`) copied from
   the Databases tab. PythonAnywhere MySQL does not use `localhost`; use the
   exact host and database name displayed for your account. Add optional AI API
   keys here if needed. Keep `.env` private and never commit it.

5. In the **Web** tab, add a manual-configuration web app with the same Python
   version as the virtual environment. Set its virtualenv to
   `/home/yourusername/.virtualenvs/schoolsync-venv`, replacing
   `yourusername` with your PythonAnywhere username.

6. Open the WSGI configuration file linked from the Web tab and replace its
   application setup with the following, updating the username and project path:

   ```python
   import os
   import sys

   project_home = "/home/yourusername/SchoolSync"
   if project_home not in sys.path:
       sys.path.insert(0, project_home)
   os.chdir(project_home)

   from app import app as application
   ```

   Importing `app` runs the app's schema checks and migrations, so make sure the
   database credentials are correct and the initial schema has been imported.

7. (Optional) In the Web tab's **Static files** section, map `/static/css/` to
   `/home/yourusername/SchoolSync/static/css/` and `/static/js/` to
   `/home/yourusername/SchoolSync/static/js/`. Do not map `/static/` or any
   uploads directory: protected student and school documents must pass through
   Flask's access checks.

8. Click **Reload** in the Web tab and open the site URL shown there. If startup
   fails, check the error log linked from that tab and verify the WSGI path,
   virtualenv, and database settings.

Use demo data until you have confirmed access controls, backups, and storage
retention on your account. Keep database credentials and API keys out of GitHub.

### Render

The included `render.yaml` configures a free Render web service. After deployment,
Render provides a public `*.onrender.com` URL. Free web services may sleep when
idle, so the first visit after a quiet period can take a little longer.

This application also needs a **publicly reachable MySQL-compatible database**;
the MySQL server on your own computer cannot be used by Render. Choose a database
provider that offers a free plan, create a database, and import
`database/schema.sql` into it before the first deployment. Keep its hostname,
username, password, and database name available.

1. Push this project to a GitHub repository.
2. In Render, choose **New → Blueprint** and connect that repository.
3. Review the `schoolsync` web service and enter the database values requested by
   the Blueprint (`DB_HOST`, `DB_USER`, `DB_PASSWORD`, and `DB_NAME`). Render
   generates a production `SECRET_KEY`; leave `DEBUG` set to `False`.
4. Deploy, then use the public URL shown on the Render service page.

Do not put database credentials or API keys in the repository. Add optional AI
provider keys (such as `GEMINI_API_KEY` or `OPENROUTER_API_KEY`) through the
service's environment settings if those features are needed.

**Free-tier limitations:** Render's free service has an ephemeral filesystem.
Files uploaded by users (admission documents, assignments, and course materials)
may disappear when the service restarts or redeploys. The app's file uploads are
not made persistent by this configuration; do not rely on free hosting for
important school records unless you also configure persistent/object storage.
Free database quotas and availability depend on the database provider. Use
non-sensitive demo data until you have verified both services and backups.

## Default Roles

The project includes these user roles:

- IT Admin
- Finance
- Faculty Advisor
- Teacher
- Principal
- Student

Each active role has a dashboard and access permissions. Enrollment is not a
separate role; its workflows are managed from the School Admin dashboard.
Finance handles student fees, teacher employment settings, leave deductions,
and saved monthly payroll.

School Admins can assign additional roles to an existing account from the
Access Roles checkboxes in User Management. The account keeps the same username
and password; users with multiple roles can switch dashboards from the profile
menu. The account's primary role remains assigned, and Student access requires
an existing student profile.

## Important Notes

### Security
- Do not expose the development `SECRET_KEY` in production.
- Keep uploaded files in the private instance directory.
- Do not expose protected upload paths directly through the web server.
- Multi-school support is under development. Until every route, report, API, upload, download, and database relationship is covered by tenant-isolation tests, use synthetic data only; do not enter real student or staff records.

### Database Availability
- Database connection failures return a safe HTTP 503; failed SQL operations return HTTP 500. Neither is reported as an empty result.
- If startup schema verification fails because the database is unavailable, restore connectivity and restart SchoolSync so its schema checks can run.

### Database Migrations
- `001_submission_feedback.sql`: Teacher submission feedback column.
- `002_admission_portal.sql`: Public applicant intake portal and school-admin review workflow.
- `003_realworld_enhancements.sql`: School events, academic calendar, conduct logs, and emergency contact details.
- `004_library_system.sql`: Library catalog (`library_books`) and circulation desk tracking (`library_issues`).
- `005_multi_school_tenancy.sql`: Adds school codes and initial tenant ownership. Back up an existing database before applying it, and apply it only once. The base `database/schema.sql` drops and recreates its database, so never re-import it over data you need.
- `006_school_scoped_admission_intake.sql`: Moves the public admission intake switch to each school.
- `007_platform_super_admin.sql`: Adds the `users.is_super_admin` flag used by the platform-level school management screens. The app also adds this column automatically at startup when it is missing.
- `008_activity_log_school_scope.sql`: Adds `activity_log.school_id` so platform-admin actions inside a school appear in that school's activity feed. The app also adds and backfills this column automatically at startup when it is missing.
- `009_school_access_expiry.sql`: Adds an optional per-school access expiry date. Startup adds the column automatically when it is missing.
- `010_multi_role_access.sql`: Creates `user_roles` and backfills each account's primary role. Startup applies it automatically when the table is missing.
- `011_remove_gr_role.sql`: Removes GR access, moves multi-role accounts to an existing role, and deactivates GR-only accounts. Startup applies it automatically when legacy GR access is detected.
- `012_finance_payroll.sql`: Adds the Finance role and teacher payroll/leave records. Startup applies it automatically when the Finance role or payroll tables are missing.
- `013_timetable_automation.sql`: Adds school timetable setup, availability, and generation drafts. Startup applies it automatically when those tables are missing.
- `014_documents_and_communications.sql`: Adds suspension/admission/pass certificate fields, indexed student search, board marksheet batch and collection registers, parent WhatsApp opt-in records, and auditable fee-reminder delivery. Startup applies its additive changes automatically.
- `015_student_certificate_receipts.sql`: Adds audited receipt tracking for issued certificates. Startup applies it automatically.
- Apply migration `005` manually only when the database has not already been migrated to multi-school; back up existing data first. Use the migration notes above for startup-applied changes, and do not apply non-idempotent migrations twice.
- The application automatically applies its startup schema checks and migrations `002`–`004`, `010`–`015`, and the documented school-scoped column/table upgrades through `ensure_schema()` in `app.py`.

#### Board marksheets and WhatsApp fee reminders

The Documents Center combines student profiles, report cards, and certificate
records. A student's Certificates & Marksheets tab tracks issued certificates,
records who confirmed receipt, and lets staff record board marksheet collection
from an incoming batch. Receipt records include the signed-in account, role, and
timestamp. New admission and suspension letters require the applicable details.
A pass certificate requires staff to confirm that the result was checked against
an official result sheet or verified school record; SchoolSync does not retrieve
board results.

Automatic WhatsApp delivery uses Meta's official Cloud API and an approved
utility template. Configure these in the deployment secret store (never in
source control): `WHATSAPP_ACCESS_TOKEN`, `WHATSAPP_PHONE_NUMBER_ID`,
`WHATSAPP_GRAPH_API_VERSION`, `WHATSAPP_FEE_TEMPLATE`, and
`WHATSAPP_TEMPLATE_LANGUAGE`. The template must accept four body values in this
order: student name, fee month, amount, and school name. The default name is
`school_fee_reminder`; create and approve a matching template in Meta before
enabling sending. Staff must record the parent's opt-in source first; opt-outs
are excluded. Delivery is reviewed and sent in batches of at most 25 eligible
parents, with per-parent status and provider message ID recorded. If Meta
settings are absent or invalid, automatic sending stays disabled. A successful
API response means Meta accepted the message, not that the parent received or
read it; SchoolSync does not currently consume WhatsApp delivery webhooks.

For long-term data growth, the student directory and marksheet register use
school-scoped, indexed prefix searches and server-side pages rather than loading
the entire historical database into the browser. Ten years of records should
not by itself make these screens slow; actual performance still depends on
database resources and indexes for other high-volume workflows, so use backups
and monitor query latency before considering archival.

The database-backed multi-school integration tests create and delete test school records. Run them only against a dedicated database whose name ends in `_Test`, with `SCHOOLSYNC_RUN_DB_TESTS=1` explicitly set.

### Multi-School Demo Setup

The shared-database trial uses a school code at login. A school code identifies
the tenant; it is not a substitute for checking ownership on every record and
file. Use synthetic data only until tenant-isolation coverage is complete.

For a **new database**, import the current `database/schema.sql` and start the app
once. Startup creates migrations `002`–`004` and, when the column is missing,
upgrades `admission_intake` to the school-scoped layout from
`006_school_scoped_admission_intake.sql`; startup also creates and backfills
`user_roles` from migration `010` when needed. The current base schema already
includes the school ownership columns; do not run migration `005` on top of it.

For an **existing single-school database**, take a verified backup first and
ensure migrations `002`–`004` have been applied. Apply migration `005` only if
that database has not already been migrated to multi-school. Startup applies the
school-scoped admission intake upgrade automatically; migration `006` can also be
applied manually if you prefer. Startup also applies migration `010` when the
`user_roles` table is missing. Never re-import `database/schema.sql` into a
database with records you need: it drops and recreates the database.

After migrations are complete, provision a school and its IT Admin from the
project environment. New schools receive 30 days of access by default; optionally
set the access end date explicitly with `--expires-on YYYY-MM-DD`:

```powershell
python -m database.manage_schools create --name "Example School" --code "EXAMPLE01" --admin-username "schooladmin" --admin-name "School Admin" --admin-email "admin@example.invalid"
```

The CLI prompts for the initial admin password without placing it in command
history. Keep the platform database credentials private. The school’s IT Admin
then creates accounts for that school’s staff and students. Integration tests
that alter school records must only run on a dedicated `_Test` database.

Platform Admins can also set the access end date while creating a school or
extend an existing school's access from **Platform Schools**. Expired schools
cannot log in, and already signed-in school users are logged out when access
expires. Extending an expired school starts the extension from today.

### Platform Administrator (Multi-School Demo Owner)

The platform administrator is the account you use while demonstrating SchoolSync
to a school. It is not tied to one school: it can list every school, create a new
school with its representative account, open any school’s workspace, and read that
school’s activity feed.

Create or update the platform administrator from the project environment:

```powershell
python -m database.manage_schools create-super-admin --username "AbWasia" --name "Abdul Wasia"
```

The command prompts for the password securely. To set it non-interactively,
append `--password "..."` (the value then appears in shell history, so prefer the
prompt on shared machines).

How the handover works:

1. Log in with any school code (for example `DEMO`), the platform username and its password.
2. The platform sidebar only shows **Platform Schools**, **Platform Activity**, and **School Reports**.
   School-level menus such as Users, Grades & Sections, and Audit Log stay hidden while you are
   in platform view.
3. Open **Platform Schools** and select **New School**. Enter the school details, the login ID
   (school code), the access end date, and the representative’s username and password.
4. Open the new school’s page to copy its login ID and representative username,
   reset the representative password if needed, and watch its activity.
5. Use **Platform Activity** for a cross-school activity feed, and **School Reports** to compare
   schools or open a school’s read-only teacher and student reports.
6. Give the school its login ID, username, and password. The representative signs
   in at the normal login page, selects the same school ID, and can then create
   that school’s staff, students, classes, and subjects.
7. To extend test access, enter the number of days in that school's **Access Until**
   column and select **Extend**. The allowed extension is 1–3650 days.

Each school only sees its own records. The platform administrator sees every school,
its activity, and its teacher/student reports without the school’s internal admin menus.
An explicit **Open School Workspace** action is still available on a school’s page when a
guided demonstration needs the full school workspace; **Return to Platform** switches back
to the read-only platform view.

### AI Material Support
The AI assistant reads uploaded academic content including:
- PDF
- DOCX
- PPTX
- TXT
- Markdown
- CSV

Supported extraction works on text-based documents. Scanned images, videos, ZIP files, and external links are not text-extracted.

## Subject

Database Management System (DBMS)  
Semester Project

## License

This project is for academic and educational use and is intended as a university/semester project demonstration.

## Screenshots

Add screenshots here once the UI is finalized for presentation.


Important: keep all real AI credentials in your local `.env` file only. Do not commit actual API keys to the repository.

The project expects `GEMINI_API_KEY` and `OPENROUTER_API_KEY` to be loaded through the environment configuration, with `.env.example` kept as a placeholder template only.

Please check routes/ai_routes.py and the AI assistant module to ensure:

- The keys are properly loaded via python-dotenv.
- The AI chatbot feature is working correctly using either Gemini or OpenRouter.
- Existing database schema, authentication, and core routes remain unchanged."
