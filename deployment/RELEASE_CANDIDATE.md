# SchoolSync deployment-safe release candidate

## Resolved implementation blockers

1. Removed `ensure_schema()` from application import/worker startup. No schema,
   role removal or demonstration seed is automatically executed at startup.
2. Added read-only schema/uniqueness readiness, SELECT-only runtime support,
   fail-closed WSGI validation and `/health/live` versus `/health/ready`.
   Alternate Flask entrypoints return safe 503s rather than serving a partial DB.
3. Retained the old initializer solely for guarded disposable local fixtures.
   Cloud targets, non-test DB names and production DEBUG settings are refused
   before SQL. No real school records are deleted/reset by the new procedure.
4. Added `python -m database.migrate check|plan|apply` for explicit migration 020.
   It checks the actual definition, skips wide storage, blocks unsafe custom
   attributes/prerequisite gaps, binds approval to the current plan, serializes
   runners, verifies postconditions and exits nonzero on failures. It never
   executes prior seed/dump/role-removal SQL and never shrinks the column.
5. Required an approved CA file for remote MySQL readiness/migration connections;
   existing certificate and hostname verification remain enabled.
6. Replaced automatic Production deployment with checks-only push/PR events and
   a disabled-by-default, exact-main-SHA, explicitly requested protected manual
   job. Actual reviewer/branch policy must verify before Azure login. Production
   database migration is never a workflow step.
7. Added Ubuntu/Python 3.11 + disposable MySQL 8.4, secret and full Flutter/APK CI
   jobs, a safe external-CI test-runner mode, and allowlisted pinned backend ZIP
   packaging with a per-file source manifest. Existing tracked SQL/offline files
   remain in history but are not shipped in the backend bundle.

## Operator migration procedure

After restoring/rehearsing on staging and reviewing a backup/maintenance window,
provide credentials through approved environment/Key Vault settings, not command
arguments. The following are future operator commands, **not production actions
performed during this task**:

```text
python -m database.migrate check --expect-host schoolsync.mysql.database.azure.com --expect-database schoolsync
python -m database.migrate plan --expect-host schoolsync.mysql.database.azure.com --expect-database schoolsync
python -m database.migrate apply --expect-host schoolsync.mysql.database.azure.com --expect-database schoolsync --approve-plan REVIEWED_PLAN_SHA256 --backup-confirmed --allow-table-copy
```

Only the last command can change schema. Narrow compatible storage widens to
64; existing width >=64 is unchanged. Custom narrow definitions must receive
separate DBA review, not a forced alteration. DDL can copy/lock and implicitly
commit on MySQL 8.4; preserve the widened column on code rollback. See the full
[runbook](AZURE_DEPLOYMENT_CHECKLIST.md).

## Verification evidence

### Executed GitHub checks

Backend verification source: `54094da5482cfc137a24ffbd9591dde41500d642`.

| Check | Recorded outcome |
|---|---|
| [Linux/Python 3.11/MySQL 8.4 backend](https://github.com/Abdul-Wasia/SchoolSync/actions/runs/47042245100/job/144033642905) | **235 passed** (41 integration/release/browser + 194 regressions); dependency/syntax checks and backend artifact upload passed |
| [Committed-source secret gate](https://github.com/Abdul-Wasia/SchoolSync/actions/runs/47042245100/job/144033340105) | Passed |
| [Linux Flutter/Android job](https://github.com/Abdul-Wasia/SchoolSync/actions/runs/47038821621/job/144021705578) | Analyze, complete tests, debug APK build, v2 signature verification and artifact upload passed at `8ecdcb1e14004f4c999024ec6026ea7c687ccb2e` |

The recorded Flutter job has identical app sources, tests, locked dependencies,
Android configuration and workflow to the backend verification source above.
These links record individual executed jobs; the earlier run containing the
Flutter success still failed overall on its old backend code. The final handoff
supplies the exact final documentation/source SHA and its complete run outcome.
Always require green checks on the exact commit selected for release.

The GitHub backend artifact for the source above contains 145 runtime files and
`schoolsync-release.json` with that full source SHA and every file's SHA-256.
Its inner ZIP SHA-256 (distinct from the upload-artifact wrapper digest) is
`9bf6c520f06225ed3a98a647a1689a909ba9a0c1111006e30f342f850ba95b8a`.
Rebuilt ZIP timestamps can change the archive digest; source/file manifest hashes
are the content comparison. A later documentation commit gets its own artifact.

### Executed local checks

| Executed local check | Result |
|---|---|
| `python -m pip check` | No broken requirements |
| `python tests/run_mobile_checks.py --predeployment` | **235 passed**: 41 real-DB/release/browser cases plus 194 browser/security regressions |
| `flutter pub get` | Passed |
| `flutter analyze` | No issues |
| `flutter test` | **49 passed** (complete suite, 16m04s) |
| `flutter build apk --debug` | Passed (30.4-second Gradle run) |
| `apksigner verify --verbose` | APK v2 signature verifies |
| Offline source secret gate on staged candidate tree | Passed: 47 exact reviewed baseline/metadata/self-test/vendor path/fingerprints; no unreviewed provider/private-key findings |

The first pushed workflow was rejected by GitHub's context validator before any
job ran: a dynamic service port cannot use `job` context in job-level `env`.
The corrective commit moves it to the SQL-test step's `env`, with a regression
assertion. No production job/deployment ran. Consult the exact latest-SHA run
for live CI results rather than treating that rejected run as executed tests.
The next valid run found a removed Android SDK `tools` package and an AWS-pattern
collision in immutable upstream html2canvas data tables. Setup now requests
`platform-tools`; the scanner exception is bound to the fully verified upstream
file SHA/path/detector and tested to reject changed bytes/private-key findings.
The subsequent MySQL 8.4 run failed closed during metadata readiness before any
migration/test execution. Metadata handling now normalizes binary text returned
by connectors; regression cases retain OTP width, role and uniqueness rejection.
Unexpected metadata failures identify only their stage and exception class,
without logging driver messages, SQL values or credentials.
Run [47040803412](https://github.com/Abdul-Wasia/SchoolSync/actions/runs/47040803412)
confirmed the metadata correction permits MySQL 8.4 migration/readiness. It then
exposed binary `SHOW COLUMNS` values in SQL assertions and a Windows-only path
assumption in an older security test. Those assertions now decode metadata and
require the filesystem-appropriate denial (403 for a resolved protected path,
404 for an absent case variant), with no file bytes returned in either case.

SQL tests used a freshly started, loopback-only MySQL 8.0.46 and Python 3.14.7,
never Azure. They exercised explicit 020 application, preservation of existing
school/OTP rows, stale/concurrent/custom-definition refusal, SELECT-only runtime
startup, production-mode original browser roles and failure readiness. A cold
production Flask import was tested with a factory that forbids all DB IO.

The debug APK is unchanged in bytes (no Flutter app-source change in this fix):

```text
flutter_app/build/app/outputs/flutter-apk/app-debug.apk
SHA-256: AAC892F825EFF304F692218A7169ABC2649B46E30C5974020D3F664714B391BB
```

The actual pinned backend archive is checked before the feature-branch push;
the exact SHA/run/artifact outcomes are supplied in final handoff. The executed
Linux/MySQL 8.4 evidence is linked above and remains separate from Azure staging
or production acceptance.

## Readiness versus deployment authorization

The goal is a technically checked, reviewable feature-branch candidate. No Azure
deployment, production migration, main merge, approval-variable enablement,
environment-policy creation or slot swap is authorized or executed here.

Remaining external release gates: successful checks on the integrated main SHA;
owner confirmation of Deployment Center/OIDC and protected environment policy;
actual Azure MySQL 8.4 schema/backup review and approved migration window; staging
files/mail/AI/QR behavior; Android device acceptance. The local SQL engine is
MySQL 8.0.46; the executed GitHub MySQL 8.4 job is recorded above. Device
acceptance remains NOT RUN until actually performed.
