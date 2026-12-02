# SchoolSync on Azure App Service + Neon Free

The Flask web app and its HTTP APIs use the selected database. PostgreSQL uses psycopg 3; MySQL remains the default. Changing engines does **not** synchronize them. The Flutter standalone SQLite demo is independent.

## Link the existing Neon project

Use a trusted workstation, Node/npm and Python 3.11. Confirm the existing project is on the Free plan. Start with a fresh database on a staging branch; a new *branch* of a populated database already contains its parent's data. Do not use the production branch to test initialization. Keep within the project's current storage/compute limits, including branches and indexes.

```powershell
npx.cmd --yes neonctl@9.10.0 login --keyring
npx.cmd --yes neonctl@9.10.0 projects list
# Substitute the confirmed IDs/names; --no-env-pull protects an existing .env.
$project = '<existing-project-id>'
$branch = '<staging-branch>'
$db = '<empty-database-name>'
$role = '<migration-owner-role>'
npx.cmd --yes neonctl@9.10.0 link --project-id $project --branch $branch --no-env-pull --no-config
$env:DATABASE_URL = (npx.cmd --yes neonctl@9.10.0 connection-string $branch --project-id $project --database-name $db --role-name $role --ssl require).Trim()
if ($LASTEXITCODE -ne 0 -or !$env:DATABASE_URL) { throw 'Could not obtain direct connection URI' }
$env:DB_BACKEND = 'postgresql'
```

Complete sign-in in your browser. The assignment captures the direct TLS URI without printing it. Don't use shell tracing, log the environment, pass a URI on a command line, or commit the local `.neon` context or `.env`. Use an existing secure `SECRET_KEY` in the process environment. Install `python -m pip install -r requirements.txt` in your virtual environment.

### Choose one initialization path

* **Synthetic trial:** `python -m database.hosted_demo init-empty` creates the schema and an inactive system row, but no public login. Then `python -m database.hosted_demo add-school --code OAK --name "Oak School" --days 18`. Enter distinct passwords at the private prompts. This creates IT admin, principal, faculty advisor, finance, teacher and student users. Add a second code for an isolation test. Do not use the legacy `seed_demo_data.py`, `schema.sql` or the MySQL dump on Neon.
* **Existing data:** back up MySQL and both file trees (`instance/` and `static/uploads/`) and test restoration first. During a write freeze, set `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD` and, for remote MySQL, `DB_SSL_CA` (trusted CA path) to a **read-only**, migrated MySQL source. With the direct Neon URI pointing at an **empty target**, run `python -m database.import_mysql` **instead of initializing it first**. The importer uses one source snapshot and one destination transaction, preserves explicit IDs, hashes and relationships, advances sequences, checks counts and constraints, and refuses schema drift or a non-empty destination. If a historical schema differs, reconcile on a restored copy; do not delete columns or rows on the original to make the import pass. No uploaded files are copied by SQL. Compare per-school counts, access dates, role assignments, sample report totals and actual downloadable files before admitting writes.
* **Fresh schema only or subsequent schema releases:** `python -m database.migrate_postgres`. Numbered files in `database/postgresql/` are transactional, serialized and checksummed. The baseline is the consolidated MySQL schema through 019; historical MySQL SQL/rollback scripts are not PostgreSQL migrations. Run as the owner with permission to install `citext`. Migrations are not run by web workers. For an empty installation provision a tenant with `python -m database.manage_schools create --help`.

### Azure configuration (existing Linux Python 3.11 App Service)

In **Settings → Environment variables → App settings**, use the following **names**. Use slot-specific settings for staging. Keep existing mail/Resend, AI and WhatsApp settings if those features are enabled. Do not put database settings into a public workflow or a mobile build.

| Name | Value |
|---|---|
| `DB_BACKEND` | `postgresql` |
| `DATABASE_URL` | Full **pooled** Neon PostgreSQL URI, TLS enabled. Prefer a Key Vault reference, e.g. `@Microsoft.KeyVault(SecretUri=https://<vault>.vault.azure.net/secrets/schoolsync-postgres/)`; grant the site's managed identity access to that secret. Set as an **App setting**, not an App Service connection string with a provider-specific prefix. |
| `SECRET_KEY` | Preserve the existing private random Flask signing secret (32+ characters); use a Key Vault reference. |
| `DEBUG` | `False` |
| `SCM_DO_BUILD_DURING_DEPLOYMENT` | `true` (Oryx installs requirements) |
| `SCHOOLSYNC_INSTANCE_PATH` | `/home/schoolsync/instance` (absolute, writable and persistent; restore existing private files there before cutover) |

For the pooled URI, use the same CLI command with `--pooled` and the runtime role instead of the migration owner; capture stdout directly into your secret manager. The runtime role needs CONNECT, USAGE on the application schema and sequences, and SELECT/INSERT/UPDATE/DELETE on application tables. Apply grants after migrations, or set corresponding default privileges for the migration owner. Do not give the runtime role schema ownership. Preserve the TLS query options returned by Neon. Do not store a Neon API key in Azure: the app only needs database credentials. After securely storing the runtime URI, remove the local process variable (`Remove-Item Env:DATABASE_URL`).

In **Configuration → Stack settings**, select Python **3.11**. Startup command: `gunicorn --bind=0.0.0.0:8000 --workers=2 --timeout=120 wsgi:application`. Enable HTTPS Only. The site must reach the Neon hostname on TCP 5432. Back up `/home/schoolsync/instance`; preserve legacy `static/uploads/` separately with a persistent mount or restored deployment path. Never serve private upload trees directly from a web server. Verify that downloads survive a restart **and a redeploy**. SQL storage does not make an ephemeral filesystem durable.

### Verification and rollback

Use an isolated workstation or CI environment. Never run the regression suite against production. Run `python -m unittest discover -s tests` with the default MySQL backend. Run `python -m unittest tests.test_hosted_demo` separately for each backend with `SCHOOLSYNC_DEMO_DB_TEST=1` and **local** disposable database creation privileges. For PostgreSQL, set `DB_BACKEND=postgresql` and `DATABASE_URL` to the local control database. For the MySQL run optionally set `SCHOOLSYNC_IMPORT_TEST_URL` to a local PostgreSQL control URI to test a real cross-engine snapshot. These smoke tests create and remove their own random databases. A separate legacy isolation suite needs an explicitly opted-in, seeded MySQL `_Test` database.

Verify `python -m flask --app wsgi:application routes`, sign in on the staging hostname, check role dashboards, multi-school reads/writes, OTP delivery, reports, trial expiry and file retrieval, then repeat on the production target during the freeze. Keep the source intact. Before any PostgreSQL writes, rollback means restoring the original `DB_BACKEND=mysql`, `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `DB_SSL_CA` settings and restarting the site. **After writes to PostgreSQL**, stop writes and reconcile/export the delta and associated files before returning to MySQL. Automatic fallback would silently split or lose updates, so connection failures are surfaced instead.
