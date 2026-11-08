# SchoolSync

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
- Multi-role dashboard system for Admin, GR Office, Finance, Teacher, Principal, and Student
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
- GR Office review and approval flow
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
└── tests/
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
| Finance / Admin Office | `fa_user` | `fa123` |
| IT Admin | `admin` | `admin123` |
| Teachers | `teacher1` … `teacher16` | `teach123` |
| Students | `student1` … `student48` | `stud123` |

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
- GR Office
- Finance/Admin Office
- Teacher
- Principal
- Student

Each role has a dedicated dashboard and access permissions.

## Important Notes

### Security
- Do not expose the development `SECRET_KEY` in production.
- Keep uploaded files in the private instance directory.
- Do not expose protected upload paths directly through the web server.

### Database Migrations
- `001_submission_feedback.sql`: Teacher submission feedback column.
- `002_admission_portal.sql`: Public applicant intake portal and GR Office review workflow.
- `003_realworld_enhancements.sql`: School events, academic calendar, conduct logs, and emergency contact details.
- `004_library_system.sql`: Library catalog (`library_books`) and circulation desk tracking (`library_issues`).
- All migrations are automatically and safely applied on startup via `ensure_schema()` in `app.py` in an additive, non-breaking manner.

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
