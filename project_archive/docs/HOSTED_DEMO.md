# Running a private SchoolSync demonstration

The website and `/api` are served by the same Flask application. On Android, select **Connect to school web app** and enter that site's HTTPS URL. Both clients use Flask's roles, forms, CSRF checks, upload handlers and database. Refresh a dashboard to see another user's changes. The separately installable Flutter APK also has a **local offline demo**; its SQLite accounts and records are independent. There is no offline replay of grades, attendance or payments into a live school.

## Select a host

For a personal, non-commercial demonstration, use the [alwaysdata Free plan](https://www.alwaysdata.com/en/offers/) and its managed MariaDB (MySQL-compatible) database. The [Free signup](https://www.alwaysdata.com/en/register/?p=2012) starts with email and password; select Free, not the time-limited Plus offer. Stop if onboarding requests payment. The advertised free limits are 1 GB of disk, 256 MB RAM, ¼ CPU and three days of backups. Database, dependencies and uploaded files must fit the quota. These are provider terms, not an availability guarantee. School trial dates below are independent of the hosting account. Confirm terms for institutional or commercial use.

[Vercel Functions](https://vercel.com/docs/functions/limitations) can serve Flask, but do not provide durable local uploads, and the 4.5 MB request limit is below SchoolSync's 16 MiB limit. Moving only SQL to a remote database would still lose documents. Render Free also has ephemeral disk. Neither config is a drop-in, full-feature deployment here. Vercel would require private object storage, direct authorized uploads/downloads, and moving schema setup out of cold starts.

## First deployment

1. Create an **empty**, dedicated MariaDB database and user. Use the provider-assigned database and host names. Deploy code in a private application directory, not a publicly browsable document root. From the verified Git commit, package only server code:

   ```sh
   git archive --format=zip -o schoolsync-web.zip HEAD app.py config.py development_server.py wsgi.py requirements.txt routes security utils database templates static/css static/js
   ```

   Transfer and extract this zip privately. Do not deploy `.git`, `.env`, historical database dumps, `instance/` contents, APKs or developer uploads. Do not expose the `database` directory via a static site.

2. Create a Python 3.11 virtual environment in your account. From the application directory run `pip install -r requirements.txt` inside it. Set the same private environment for the shell commands below and the WSGI site: `DEBUG=False`, a new random `SECRET_KEY` (at least 32 characters), `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`. Set `DB_SSL_CA` to the trusted CA bundle for the database endpoint so the connector verifies both certificate and hostname. Keep secrets in the provider's environment or a mode-600 `.env` outside the public document root. Never place them in Flutter, GitHub issues or the repository.

3. Initialize **once**, with the site stopped:

   ```sh
   python -m database.hosted_demo init-empty
   python -c "from app import ensure_schema; ensure_schema()"
   python -m database.hosted_demo add-school --code OAK --name 'Oak Academy' --days 18
   python -m database.hosted_demo add-school --code PINE --name 'Pine School' --days 18
   ```

   `init-empty` refuses a non-empty database and loads table definitions only. Never import `schema.sql` directly into an existing database: it contains a `DROP DATABASE` and public development credentials. MySQL DDL is not transactional: if initialization fails, inspect the error and start with a new empty demo database. Do not clear an existing one.

   Each school has six prompted passwords (`admin`, `principal`, `advisor`, `finance`, `teacher`, `student`); use a password manager and separate passwords across schools. There is no pre-created platform owner. If needed, provision one privately with `python -m database.manage_schools create-super-admin --username OWNER`. Each new trial includes a Grade 8 mathematics section, attendance, a teaching assignment, weekly load and reviewed Monday/Wednesday availability for FA timetable generation. Expiry is inclusive: an 18-day trial includes today and the next 17 calendar days. Re-using a code does not renew it. Role enrollment is under school administration on the web.

4. Add a **Python WSGI** site, choose the virtual environment, set the working directory to the application directory, and point it at `wsgi.py` (callable `application`). Use the provided HTTPS hostname and redirect HTTP to HTTPS. Route requests through Flask; do **not** map `/static/uploads` or `/instance` directly in the web server. Keep the application's writable `instance/` and `static/uploads/` directories on persistent disk across deployments. Back up both alongside the database and test restoring them together.

5. OTP delivery needs a configured Resend sender; use synthetic accounts and leave `RESEND_TEST_TO` unset. AI responses need a supported provider key. WhatsApp bulk sending requires Meta credentials, consent and an approved template. These external providers have separate quotas and onboarding; no demo key or paid service is included. Use only synthetic records in this demo.

## Android

From `flutter_app/`, run `flutter pub get` and `flutter build apk --release`. Optionally add `--dart-define=SCHOOLSYNC_URL=https://YOUR-ACTUAL-SITE` to prefill the address. Only the URL belongs here. Install `build/app/outputs/flutter-apk/app-release.apk` on Android 7.0 or later. This repository's release configuration uses a debug signing key for sideloaded demos; use a private signing key for store distribution. Live access needs internet. The Android system file picker is available for uploads in the embedded web view.

The current offline release removes Android's `INTERNET` permission, so its
Connect screen cannot reach a hosted server. These live-access steps require a
separately prepared network-enabled build.

## Verification and handoff

- Run `python -m unittest discover -s tests` on a dedicated **development test database**, never the hosted demo or production. Some legacy suites write fixtures. To exercise the new fresh-database integration test by itself, set `SCHOOLSYNC_DEMO_DB_TEST=1` and run `python -m unittest tests.test_hosted_demo`. It requires a **local** MySQL-compatible test user allowed to create and drop a randomly named test database. It creates two trial schools, signs in all six roles, checks school access and expiry, publishes an FA draft, reads it as a student and uploads a PDF as a teacher.
- In `flutter_app/`, run `flutter analyze`, `flutter test`, and `flutter build apk --release`.
- On the actual host, sign into OAK on a phone and desktop. Publish a timetable on one; refresh the other as a student. Upload a small PDF as a teacher on the phone and retrieve it through the assigned student's course. Confirm PINE cannot read it. Restart the WSGI site and verify both the PDF bytes and timetable survive. Check browser-specific downloads, printing, role switching, admissions, fees, payroll, attendance and password recovery on the target Android version before inviting demo users.
- Local integration tests are not evidence of a successful cloud deployment, physical-device run, or delivery by a third-party provider.
