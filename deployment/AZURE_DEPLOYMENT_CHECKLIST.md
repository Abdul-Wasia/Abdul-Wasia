# SchoolSync controlled migration / deployment / rollback runbook

The feature branch now contains the blocker fixes. It is a **reviewable release
candidate**, not permission to deploy. No production migration, Azure deployment,
main merge, repository-variable enablement or slot swap is part of preparation.

## 1. Runtime startup is read-only

- Importing `app.py` performs no DB IO or schema/data initialization.
- Production entrypoint `wsgi:application` runs a read-only critical schema
  contract and raises on failure; the old log-and-continue behavior is removed.
- `python app.py` checks before listening. Alternate `app:app` entrypoints also
  gate requests, return safe 503s when not ready, and never run migrations.
- `GET /health/live` reports only process liveness. `GET /health/ready` checks
  metadata/constraints afresh and returns 200 or a safe 503 without private data.
- The 30-second request readiness cache is keyed to the configured DB target.
- The old `ensure_schema()` is retained only for existing disposable fixtures:
  DEBUG plus loopback plus an exact test-name pattern is required before SQL.
  It is not a production upgrade API. Legacy role-removal/demonstration seed
  operations are never invoked by normal startup or the production migrator.

The runtime account needs its existing business CRUD grants and metadata
visibility, not ALTER/CREATE privileges. A SELECT-only account was sufficient
for the readiness contract in disposable SQL tests.

## 2. Explicit MySQL migration 020

Use the separate command below from a trusted administrative environment,
with credentials already provided through the approved environment/secret store.
Never put passwords, private keys or full connection strings in CLI arguments,
Git, APK defines, screenshots or logs. Do not execute these on production during
preparation. `check`/`plan` perform metadata SELECTs only; `apply` is separate.

```text
python -m database.migrate check --expect-host schoolsync.mysql.database.azure.com --expect-database schoolsync
python -m database.migrate plan --expect-host schoolsync.mysql.database.azure.com --expect-database schoolsync
```

`check` requires the prior website schema and OTP character storage >=64.
`plan` permits the old narrow OTP column while checking the other prerequisites.
It reports one action:

| Action | Meaning |
|---|---|
| `already_satisfied` | Existing NOT NULL char/varchar is >=64; no shrink/DDL |
| `widen` | Compatible narrow NOT NULL InnoDB column, without custom default/comment/extra attributes or different collation |
| `blocked` | Missing prior baseline, unexpected definition, or custom narrow attributes requiring separate DBA review |

The plan includes a SHA-256 approval checksum bound to the target, migration
file checksum and current definition. It is an operator review checksum, not
an authentication credential. No default/comment contents or OTP values are
printed. Host/database must exactly match Config; remote MySQL also requires
an existing approved `DB_SSL_CA` file before a connection is opened.

After the DBA verifies backup/restore, reviews the plan, obtains approval and
opens the maintenance window, the future apply command is:

```text
python -m database.migrate apply --expect-host schoolsync.mysql.database.azure.com --expect-database schoolsync --approve-plan REVIEWED_PLAN_SHA256 --backup-confirmed --allow-table-copy
```

The runner re-inspects the definition under a per-database advisory lock, rejects
stale plans/concurrent runners, limits metadata lock waiting, executes only the
reviewed 020 DDL if needed, and verifies the full runtime contract afterward.
Errors exit nonzero, with no sensitive driver diagnostics. No business records
are deleted/reset and no prior SQL file/seed/dump is automatically executed.
If older prerequisites are missing, stop for a separately reviewed upgrade;
do not run the broad local fixture bootstrap against Azure.

### MySQL 8.4 compatibility and locking

The reference SQL is valid MySQL 8.4:

```sql
ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(64) NOT NULL;
```

For utf8mb4, maximum storage changes from 24 bytes to 256 bytes, crossing the
VARCHAR length-prefix boundary. A table copy and metadata locks may be required.
The runner does not force INPLACE/INSTANT/LOCK=NONE or promise zero downtime.
DDL implicitly commits; do not assume rollback can undo a failed DDL sequence.
An unrelated administrator must not perform concurrent DDL during the approved
window; the advisory lock serializes this runner, not arbitrary DBA sessions.

Existing wide/custom definitions are preserved by skipping or blocking, rather
than blindly replacing defaults/collations or shrinking data. Restore/rollback
must retain the widened OTP column; never truncate it back to six characters.

## 3. Required settings and backups

Before any production apply/deploy:

- [ ] Confirm the actual subscription/resource group/app/hostname in Azure.
- [ ] Record the last successful deployment artifact SHA/settings privately.
- [ ] Confirm automated backup/PITR retention and a successful on-demand backup.
  Rehearse restore to a **new isolated server**, not an overwrite of live data.
- [ ] Back up private upload bytes and legacy static uploads as well as MySQL.
- [ ] Have the DBA privately review `production_preflight.sql` and any full DDL
  required to approve 020. The prepared SQL is read-only and is not auto-run.
- [ ] Confirm no real account reuses public demo/test credentials.

| Setting | Required intent |
|---|---|
| `DEBUG` | `false`; no debugger/demo provisioning |
| `SECRET_KEY` | Stable strong secret >=32 characters, private, consistent across cooperating workers |
| `DB_BACKEND` | Explicit `mysql` |
| `DB_HOST` / `DB_PORT` | Verified Azure MySQL host / `3306` |
| `DB_NAME` | Explicit `schoolsync` (code default has different case) |
| `DB_USER` / `DB_PASSWORD` | Approved runtime identity from the secret store; use a separate administrative identity for migration |
| `DB_SSL_CA` | Approved readable CA file in Linux; remote startup/migrator refuse missing CA configuration |
| `SCHOOLSYNC_INSTANCE_PATH` | Absolute durable private location, e.g. `/home/schoolsync/instance` |
| `SCM_DO_BUILD_DURING_DEPLOYMENT` | `true` for the reviewed Oryx source ZIP; never upload a Windows venv |
| Filesystem persistence | Verify actual persistent `/home`/storage behavior for the chosen App Service plan |
| Mail / AI / WhatsApp | Backend-only secret-store settings for enabled providers; verified mail sender; `RESEND_TEST_TO` empty for real delivery |

Enable HTTPS Only/approved TLS and network restrictions. `PRIVATE_*_FOLDER`
handler config names are not automatically environment mappings: use the
supported instance-path setting unless separately implementing those mappings.
Preserve existing bytes at paths expected by old private/static file references
before replacing an artifact. Source bundles intentionally contain no uploads.

Staging uses isolated DB credentials, storage, mail routing and secret key,
configured as slot-specific where applicable. A slot swap does not isolate a
shared DB or undo a migration. Validate generated QR URLs use the HTTPS public
origin behind Azure TLS termination.

## 4. Automated checks and production gates

`.github/workflows/main_schoolsync.yml` now runs:

1. Offline committed-source secret gate, with a fixed reviewed baseline and
   no blanket allowance for new test/provider/key findings.
2. Ubuntu/Python 3.11 and ephemeral MySQL 8.4 SQL/browser/security/release tests.
   CI mode refuses non-loopback/non-test/nonempty DBs; it never resets tables.
3. Flutter dependency resolution, analyze, all tests, debug APK build/signature.
4. A pinned-commit backend ZIP with a file/hash manifest, using an allowlist.
   No `.env`, signing keys, `.kilo`, Flutter/offline app, instance/uploads,
   SQL dumps/seeders/archives or broad repository copy enters the artifact.

Push/PR events cannot enter the production job. Production remains disabled
unless **all** of these are explicitly satisfied by the owner:

- GitHub repository is `Abdul-Wasia/SchoolSync` and ref is `main`.
- A manual `workflow_dispatch` requests production, confirms the exact run SHA
  and acknowledges DBA migration/backup/staging acceptance.
- Repository variable `SCHOOLSYNC_PRODUCTION_DEPLOYMENT_ENABLED` is set to
  `true` by an authorized owner (missing means disabled).
- Backend, secret and Flutter jobs succeed.
- GitHub environment `production` exists with required reviewers, prevention
  of self-review, and protected-branch restrictions.
- Before Azure login, the job reads/verifies the actual environment policy.
  Missing rules or API read permission fail closed, even if an environment was
  accidentally created without reviewers.

The workflow never applies production DB migrations. No enable variable,
environment rule or Azure setting is created/changed automatically here.

### Repository and OIDC association

Confirm Deployment Center privately; a correct Git remote is not proof of its
live source. If still connected to `Abdul-Wasia/Abdul-Wasia`, pause the old
workflow/webhook, record the configuration, Disconnect, and reconnect GitHub
Organization `Abdul-Wasia` / Repository `SchoolSync` only after approval.
Disconnecting does not delete/disable the old workflow. Preview Portal-generated
files before Save: saving can itself trigger deployment. Use staging first.

With the protected `production` environment, OIDC trust must match
`repo:Abdul-Wasia/SchoolSync:environment:production`, audience `api://AzureADTokenExchange`.
Provide the existing workflow's Azure client/tenant/subscription references in
the correct repository/environment and scope Website Contributor to the intended
app/slot. Remove obsolete wrong-repository trust only after dependency review.
Do not manually dispatch Production to test connection wiring.

## 5. Review, push, stage and approve

The blocker fixes are committed/pushed **only to the existing feature branch**,
not main. `.kilo/` remains unrelated/untracked. `f9508b8` and its tracked SQL dump
are not rewritten/deleted; the runtime ZIP excludes that dump and offline code.
Review every commit in the eventual PR, retain main's newer `azure_preflight.py`,
and do not merge automatically. Re-run checks on the final integrated SHA.

Build/check commands (local disposable testing only):

```powershell
python -m pip install -r requirements.txt -r deployment/requirements-checks.txt
python tests/run_mobile_checks.py --predeployment
```

CI uses `--existing-local-server --predeployment` with its explicit disposable
acknowledgement and an empty CI-owned DB. Never use unguarded legacy unittest
discovery with production `.env` settings. No migration credentials belong in CI
checks or mobile builds.

On isolated staging, use the controlled migrator, then startup:

```text
gunicorn --bind=0.0.0.0:8000 --workers=1 --threads=4 --timeout=120 --error-logfile=- wsgi:application
```

Rehearse the actual Linux Python/MySQL versions, durable files, all six browser
roles, phone cases in ANDROID_ACCEPTANCE.md and provider/QR behavior. One worker
is a controlled initial rollout setting, not a capacity recommendation. Record
the approved source SHA and artifact manifest/hash. Stop until the owner approves
production settings, backup, migration, artifact and release window.

## 6. Post-approval health and rollback

| Health check | Required result |
|---|---|
| `/health/live` | 200 process liveness only |
| `/health/ready` | 200 JSON contract; 503 on DB/schema failure |
| `/login`, static JS | 200 HTML/asset, no debugger/default Azure site |
| `/api/auth/session` | 200 JSON secure cookie/CSRF exchange; gated by readiness |
| Anonymous user-info / modules | false logged-in state / 401 JSON, no school data |
| Authenticated original browser + native roles | Correct school/role, HTML versus JSON maintained |
| Missing CSRF / foreign IDs / signed-out files | Denied without writes/data disclosure |

Never log cookies, OTPs, private access codes, request bodies or passwords.
Watch 503/5xx, migration/startup errors, file loss, auth loops and latencies.
Use approved test accounts; production write smoke tests need separate approval.

For rollback, stop the rollout/writes if integrity is uncertain, retain sanitized
logs and artifact IDs, and restore the last rehearsed application artifact/slot
with approval. **Keep OTP width >=64.** A code swap does not revert database or
role/business writes. If data recovery is necessary, restore Azure PITR/backup
to a new server, validate/reconcile post-backup writes and explicitly approve
cutover/network/config changes. Restore private bytes consistently; never delete
new uploads or blindly overwrite the live DB. Verify old-code compatibility with
the forward schema and communicate mobile availability/re-login requirements.

References: [Azure Python](https://learn.microsoft.com/en-us/azure/app-service/configure-language-python),
[Deployment Center](https://learn.microsoft.com/en-us/azure/app-service/deploy-continuous-deployment),
[Azure MySQL restore](https://learn.microsoft.com/en-us/azure/mysql/flexible-server/concepts-backup-restore),
[MySQL 8.4 online DDL](https://docs.oracle.com/cd/E17952_01/mysql-8.4-en/innodb-online-ddl-operations.html).
