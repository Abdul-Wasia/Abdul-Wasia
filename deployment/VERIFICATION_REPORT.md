# SchoolSync final pre-deployment verification

**Historical pre-fix assessment.** The startup/workflow blockers recorded below
are resolved in the subsequent release-candidate implementation. Use
[RELEASE_CANDIDATE.md](RELEASE_CANDIDATE.md) and the updated
[runbook](AZURE_DEPLOYMENT_CHECKLIST.md) for current procedures/results. The
no-push/uncommitted statements below describe that earlier verification session,
not the later explicitly requested feature-branch fix/push.

Date: 2026-12-03. **Result: local verification passed; production deployment is
NOT yet approved (NO-GO until release gates are resolved).**

No Azure configuration, production database migration, production write, real
push, main merge, workflow dispatch, slot swap or repository reconnection was
performed. No credentials/private keys are reproduced in these materials.

## 1. Actual Git state

The requested implementation commits are present in order:

- `39f837e8d77b68dd22bec317329ea025572063b6`
- `270a72460dd8896b1fb9bc730aeeb93b80787f7f`

The branch has since advanced to
`f9508b80736cc9d9efac208483359c12bab71b4d`, which adds
`database/azure_schema.sql` and changes three offline-demo files. These changes
were already committed and pushed before this verification; history was not
rewritten and those files were not staged/committed again here.

Initial worktree state was only untracked `.kilo/`. Earlier unrelated offline
edits are no longer loose local modifications: they are in `f9508b8`.
`flutter_app/lib/dashboard.dart` has no substantive current diff. The new
verification documents/helper/tests and the opt-in runner flag are intentionally
left uncommitted for review. They do not alter production application behavior.

Observed correct fetch/push remote:
`https://github.com/Abdul-Wasia/SchoolSync.git`.

`git ls-remote --heads origin` confirmed the remote feature branch at `f9508b8`.
The non-mutating push rehearsal:

```text
git push --dry-run --porcelain origin HEAD:refs/heads/feature/mobile-live-completion
[up to date]
```

No real push was required or executed. `origin/main` is at `79f29bb` and the
feature/main comparison is **2 commits on main / 3 on the feature** since merge
base `97d3209`. Main's additional read-only `azure_preflight.py` should be kept.
Use the clean-release-worktree steps in the runbook if excluding `f9508b8`;
do not force-push or automatically merge/revert someone's committed work.

## 2. Source review

Both commit file lists/diffs and changed authentication, API, authorization,
shared rendering, upload payload and schema paths were inspected:

- `app.py`, `routes/auth_routes.py`, `routes/api_routes.py`,
  `routes/mobile_routes.py`, `routes/mobile_admission_routes.py`;
- role guards/role lookup/CSRF in `routes/role_access.py`, `security/csrf.py`,
  `security/mobile_payload.py` and presentation in `utils/mobile_responses.py`;
- changed browser modules including admin/admission/AI/document/library/student
  routes and shared-renderer imports in other role/calendar/notice modules;
- `database/schema.sql`, migration 020, configuration/connection handling,
  `wsgi.py` and the unchanged Azure workflow/requirements.

Findings verified in local tests:

- Original browser requests still receive HTML; the mobile flag is request-local
  and does not turn a subsequent browser dashboard into JSON.
- Original six school roles and explicit platform-school context remain enforced.
- API login rotates session/CSRF state; canonical and legacy login/session URLs
  share validation, throttling and checks. No Flutter-to-MySQL path is used.
- API reads/writes use authenticated school context and protected file handlers.
- Private-code applicant APIs reuse the existing admission lifecycle and do not
  grant staff roles. The applicant code is disclosed once, not in staff/status
  responses, and stored as a digest in the database.
- Browser validation flashes become API failures rather than false successes;
  submission edits preserve existing file attachments.
- Audit events, library atomic inventory changes, scoped analytics/conduct and
  document access checks are retained.

### Backward-compatibility boundary

Browser JavaScript references notifications and `/api/grades`,
`/api/sections/<grade>` and `/api/subjects/<grade>`; these paths were checked.
Role dashboards and top-level original browser views passed production-mode
checks with `TESTING=False` and HTTPS secure cookies.

This release intentionally is **not fully backward-compatible with every old
JSON shortcut**. Legacy fee/document shortcuts, raw payroll insertion,
admission shortcuts, academic writes and account mutations return 410 and point
to the shared v1 workflows. Whole-school academic legacy reads reject student/
teacher roles with 403. Inventory external clients before release; do not call
these security-driven changes an unchanged API contract. Detailed mapping is
in `routes/api_routes.py:protect_legacy_api` and `flutter_app/API_INTEGRATION.md`.

## 3. Executed verification

| Check executed in this session | Result |
|---|---|
| `.venv\Scripts\python.exe tests/run_mobile_checks.py --predeployment` | **219 passed**: 25 real DB/integration/predeployment tests and 194 isolated browser/security regressions |
| New original-browser checks | Six role views and original module pages render HTML with `TESTING=False`; role revocation, secure cookies, CSRF and school-scoped AJAX pass |
| Exact migration-file execution | Passed on disposable MySQL 8.0.46 for utf8mb4 and latin1, with row/companion-field preservation, full SHA-256 storage and repeat execution |
| `flutter analyze` | No issues |
| `flutter test test/live_integration_test.dart test/server_connect_screen_test.dart` | **21 passed** |
| APK SHA-256 | Matches the recorded artifact below |
| `apksigner verify --verbose --print-certs` | Verified, Android Debug RSA-2048, APK v2 signature |
| Real remote push rehearsal | Dry-run only; feature branch up to date on SchoolSync |
| Secret scan | Tool self-check passed; full committed text snapshots scanned, candidates contextually reviewed separately |

The test runner starts a separate MySQL process on a random **127.0.0.1-only**
port under an approved temporary directory and sets disposable credentials
before Flask import. The added migration test creates/drops randomly named
schemas only under that guarded local server. No Azure MySQL connection or
production migration was made. Tests used Python **3.14.7** and MySQL **8.0.46**;
an Azure Linux Python-3.11/MySQL-8.4 staging rehearsal remains unexecuted.

The older full Flutter-suite result in `flutter_app/TEST_REPORT.md` is historical;
the complete suite/device tests were not rerun or claimed in this session.
External email, AI and WhatsApp delivery were not tested. The existing 194 unit
regressions isolate the shared audit writer; real integration retains SQL audit
writes. The new browser tests deliberately avoid the testing-mode role bypass.

## 4. Migration 020 compatibility decision

**Syntax and intended widening: compatible with MySQL 8.4. Approval for the
actual Azure schema: pending DBA preflight and backup.**

- It widens the source's six-character NOT NULL column to 64 for hashed OTPs.
  It has no table drop, row deletion, seed insert or explicit database selection.
- DDL implicitly commits. It does not support transaction-based undo.
- Under utf8mb4 it crosses the one-/two-byte VARCHAR length-prefix boundary and
  can require a table copy/locking; it is not guaranteed INPLACE/INSTANT/LOCK=NONE.
- A plain MODIFY may lose omitted custom attributes. Do not shrink a wider
  production column or assume its default/collation/nullability matches source.
- Keep the widened column on application rollback; do not shrink to six and
  truncate valid hash storage.

MySQL 8.4 documentation was reviewed via Oracle's official mirrored manual.
The actual Azure table definition, data counts, lock duration, permissions and
server version were not queried. See `production_preflight.sql` and the runbook.

## 5. Secret scan decision

See [SECRET_SCAN_REVIEW.md](SECRET_SCAN_REVIEW.md). `detect-secrets==1.5.0`
scanned 309/314/315 text blobs at the two implementation commits/current tip,
respectively. It produced **224 candidate occurrences / 44 unique path-and-
fingerprint pairs**. These are existing public offline-demo literals, synthetic
test credentials/mock secrets, an example Basic Auth URL and Flutter revision
metadata, not identified production provider/DB credentials or private keys.

No high-confidence production credential/key was identified in the reviewed
committed text; no sensitive environment/signing-key filenames were tracked in
these snapshots. This is not an automated zero-finding pass or proof that demo
credentials have never been reused in production. Sixteen binary blobs per
snapshot and older unreachable history were outside the text scan. No actual
secret values, environment files or provider verification requests were emitted.

## 6. Live/deployment observations and blockers

Read-only HTTPS checks in this session:

- `/login`: serves SchoolSync login HTML.
- `/api/auth/session`: **404**, so the reviewed mobile API is not present there.

These probes do not diagnose database health. No production authentication or
business writes were attempted. Azure/GitHub CLIs were unavailable, so the actual
Deployment Center association, app settings, identity trust and live DB version
remain owner-verification items; the correct Git remote alone does not prove
Azure is connected to the right repository.

| Gate | Required before production |
|---|---|
| Startup schema mutations | Separate/gate migrations or explicitly approve/rehearse the entire import-time `ensure_schema()` batch; it currently can execute many DDL/DML migrations, including legacy role removal, and log/continue after DB failures |
| Deployment trigger/target | Existing workflow auto-deploys main/manual dispatch straight to Production, without tests or protected environment approval; correct/gate this before merge/dispatch |
| Broad artifact / extra commit | Review/exclude already-pushed SQL dump/offline changes; exclude private files, archives, uploads and seed/dump files from artifact |
| Azure schema/runtime | Backup, read-only preflight and restored Linux Python-3.11/MySQL-8.4 rehearsal; local 8.0 tests are insufficient for final Azure approval |
| Repository/OIDC wiring | Owner confirms Deployment Center, old workflow/webhooks and new-repo identity trust; reconnection can itself trigger deployment |
| Storage / health | Persistent instance path with old bytes preserved; genuine DB readiness, not only anonymous bootstrap/login-page status |
| Native acceptance | Execute `ANDROID_ACCEPTANCE.md` on isolated staging; no phone/emulator checks were performed |

## 7. APK and handoff

```text
D:\Project\SchoolSync\flutter_app\build\app\outputs\flutter-apk\app-debug.apk
SHA-256: AAC892F825EFF304F692218A7169ABC2649B46E30C5974020D3F664714B391BB
Package: com.schoolsync.app
Version: 2.0.0 / 2
```

- [Azure exact staged/production/rollback steps](AZURE_DEPLOYMENT_CHECKLIST.md)
- [Prepared Android acceptance cases — all NOT RUN](ANDROID_ACCEPTANCE.md)
- [Redacted committed-source secret review](SECRET_SCAN_REVIEW.md)
- [Read-only DBA preflight SQL — NOT executed on Azure](production_preflight.sql)

The verification additions are uncommitted for review. No accidental `.kilo/`,
SQL dump or offline-demo modification was committed. Stop here before production
changes; tests passing is not deployment authorization.
