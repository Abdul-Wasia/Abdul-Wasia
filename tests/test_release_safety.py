"""Startup, migration, archive and deployment-gate regressions (no production IO)."""
from contextlib import contextmanager
import hashlib
import importlib
import os
from pathlib import Path
import secrets
import subprocess
import sys
import unittest
from unittest.mock import patch
from uuid import uuid4

import yaml

from config import Config
from database.connection import get_db, query
from database import migrate, schema_readiness
from deployment.build_backend_bundle import allowed_path
from deployment.verify_production_gate import verify_environment, verify_intent
from deployment.check_secrets import reviewed_vendor_finding, VENDOR_SHA256


ROOT = Path(__file__).resolve().parents[1]


class ReleaseSafetyUnitTests(unittest.TestCase):
    def test_binary_mysql_metadata_is_normalized_without_writes_or_skipped_checks(self):
        representation = bytearray
        otp_width = 64
        role_definition = "enum('IT_Admin','Principal','Finance','FA','Teacher','Student')"
        missing_index = None

        def encoded(value):
            return representation(value.encode())

        class Cursor:
            indexes = False
            def execute(self, sql):
                if not sql.lstrip().startswith('SELECT'):
                    raise AssertionError('Runtime attempted a non-read statement.')
                self.indexes = 'STATISTICS' in sql
            def fetchall(self):
                if self.indexes:
                    return [{'table_name': encoded(t), 'index_name': encoded('constraint'), 'column_name': encoded(c)}
                            for t, names in schema_readiness.REQUIRED_UNIQUE_KEYS.items() if t != missing_index for c in names]
                return [{'table_name': encoded(t), 'column_name': encoded(c), 'data_type': encoded('varchar'),
                         'column_type': encoded(role_definition if c in {'user_type', 'target_role'} else 'varchar(255)'),
                         'max_length': otp_width if (t, c) == ('otp_codes', 'code') else 255, 'nullable': encoded('NO')}
                        for t, names in schema_readiness.REQUIRED_COLUMNS.items() for c in names]
            def close(self):
                pass
        class Connection:
            def cursor(self, **kwargs):
                return Cursor()
            def rollback(self):
                pass
            def close(self):
                pass
        with patch.multiple(Config, DB_BACKEND='mysql', DB_HOST='127.0.0.1'):
            for representation in (bytes, bytearray, memoryview):
                with self.subTest(representation=representation.__name__):
                    self.assertEqual(schema_readiness.check_schema(connection_factory=Connection)['status'], 'ready')
            otp_width = 6
            with self.assertRaisesRegex(schema_readiness.SchemaReadinessError, 'requires approved migration 020'):
                schema_readiness.check_schema(connection_factory=Connection)
            self.assertEqual(schema_readiness.check_schema(connection_factory=Connection, allow_legacy_otp=True)['status'], 'ready')
            otp_width = 64
            role_definition = "enum('Student')"
            with self.assertRaisesRegex(schema_readiness.SchemaReadinessError, 'lacks required role values'):
                schema_readiness.check_schema(connection_factory=Connection)
            role_definition = "enum('IT_Admin','Principal','Finance','FA','Teacher','Student')"
            missing_index = 'users'
            with self.assertRaisesRegex(schema_readiness.SchemaReadinessError, 'missing a required uniqueness constraint'):
                schema_readiness.check_schema(connection_factory=Connection)

    def test_vendor_false_positive_is_bound_to_exact_upstream_bytes_and_detector(self):
        entry = ('static/js/vendor/html2canvas.min.js', 'AWS Access Key', 'fingerprint')
        self.assertTrue(reviewed_vendor_finding(entry, VENDOR_SHA256))
        self.assertFalse(reviewed_vendor_finding(entry, 'changed-file'))
        self.assertFalse(reviewed_vendor_finding(('static/js/new.js', entry[1], entry[2]), VENDOR_SHA256))
        self.assertFalse(reviewed_vendor_finding((entry[0], 'Private Key', entry[2]), VENDOR_SHA256))
    def test_cold_flask_import_performs_no_database_io_even_in_production_mode(self):
        env = {**os.environ, 'DEBUG': 'false', 'SECRET_KEY': secrets.token_urlsafe(48),
               'DB_BACKEND': 'mysql', 'DB_HOST': 'unreachable.invalid', 'DATABASE_URL': ''}
        code = "from unittest.mock import patch; p=patch('database.connection.get_db',side_effect=AssertionError('DB IO during import')); p.start(); import app; print('PURE_IMPORT_OK')"
        result = subprocess.run([sys.executable, '-c', code], cwd=ROOT, env=env,
                                capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, 'Production Flask import must not open any database connection.')
        self.assertIn('PURE_IMPORT_OK', result.stdout)

    def test_wsgi_does_not_ignore_failed_schema_validation(self):
        import app
        sys.modules.pop('wsgi', None)
        with patch.object(app, 'verify_runtime_schema', side_effect=schema_readiness.SchemaReadinessError('Missing required schema.')) as check:
            with self.assertRaises(schema_readiness.SchemaReadinessError):
                importlib.import_module('wsgi')
            check.assert_called_once_with(force=True)

    def test_legacy_bootstrap_refuses_cloud_and_non_test_databases_before_sql(self):
        import app
        for host, database, debug in [('schoolsync.mysql.database.azure.com', 'schoolsync', True),
                                      ('127.0.0.1', 'schoolsync', True), ('127.0.0.1', 'schoolsync_mobile_test', False)]:
            with patch.multiple(Config, DB_BACKEND='mysql', DB_HOST=host, DB_NAME=database, DEBUG=debug), patch.object(app, 'query') as sql:
                with self.assertRaises(RuntimeError):
                    app.ensure_schema()
                sql.assert_not_called()

    def test_missing_readiness_is_safe_503_and_health_live_is_not_fake_db_readiness(self):
        import app
        with patch.dict(app.app.config, TESTING=False), patch.object(app, '_readiness_target', None), patch.object(
                schema_readiness, 'check_schema', side_effect=schema_readiness.SchemaReadinessError('Internal schema details.')), patch.object(app, 'ensure_schema') as legacy:
            client = app.app.test_client()
            self.assertEqual(client.get('/health/live').status_code, 200)
            ready = client.get('/health/ready')
            self.assertEqual(ready.status_code, 503)
            self.assertNotIn('Internal', ready.get_data(as_text=True))
            self.assertEqual(client.get('/api/auth/session').status_code, 503)
            self.assertEqual(client.get('/login').status_code, 503)
            legacy.assert_not_called()

    def test_migration_target_and_approval_are_checked_before_a_connection(self):
        with patch.object(migrate, 'get_db') as db:
            with self.assertRaises(migrate.MigrationError):
                migrate.plan_020('wrong.invalid', 'wrong_database')
            with self.assertRaises(migrate.MigrationError):
                migrate.apply_020(Config.DB_HOST, Config.DB_NAME, '', False, False)
            db.assert_not_called()

    def test_remote_mysql_requires_verified_tls_configuration_before_connection(self):
        with patch.multiple(Config, DB_BACKEND='mysql', DB_HOST='schoolsync.mysql.database.azure.com', DB_NAME='schoolsync', DB_SSL_CA=''), patch.object(
                migrate, 'get_db') as db, patch.object(schema_readiness, 'get_db') as ready_db:
            with self.assertRaises(migrate.MigrationError):
                migrate.plan_020(Config.DB_HOST, Config.DB_NAME)
            with self.assertRaises(schema_readiness.SchemaReadinessError):
                schema_readiness.check_schema()
            db.assert_not_called()
            ready_db.assert_not_called()

    def test_backend_allowlist_excludes_data_secrets_unrelated_demo_and_archives(self):
        for name in ('app.py', 'wsgi.py', 'database/migrate.py', 'database/schema_readiness.py',
                     'database/migrations/020_otp_hash_storage.sql', 'routes/auth_routes.py', 'templates/auth/login.html', 'static/js/main.js'):
            self.assertTrue(allowed_path(name), name)
        for name in ('.env', '.env.example', '.kilo/agents/test.md', 'database/azure_schema.sql', 'database/schema.sql',
                     'database/seed_demo_data.py', 'database/migrations/011_remove_gr_role.sql', 'flutter_app/lib/local_database.dart',
                     'flutter_app/android/key.properties', 'instance/submissions/student.pdf', 'static/uploads/student.pdf',
                     'static/secrets.pem', 'project_archive/database_backups/schoolsync.sql', '.git/config'):
            self.assertFalse(allowed_path(name), name)
        for name in ('static/a\\..\\..\\.env', 'static/../app.py', 'static/drive:secret', '/app.py'):
            self.assertFalse(allowed_path(name), name)

    def test_production_intent_is_never_automatic_or_wrong_repository_branch_sha(self):
        good = {'GITHUB_REPOSITORY': 'Abdul-Wasia/SchoolSync', 'GITHUB_EVENT_NAME': 'workflow_dispatch',
                'GITHUB_REF': 'refs/heads/main', 'DEPLOY_ENABLED': 'true', 'DEPLOY_REQUESTED': 'true',
                'BACKUP_MIGRATION_CONFIRMED': 'true', 'GITHUB_SHA': '0' * 40, 'CONFIRM_RELEASE_SHA': '0' * 40}
        verify_intent(good)
        for key, value in [('GITHUB_EVENT_NAME', 'push'), ('GITHUB_EVENT_NAME', 'pull_request'),
                           ('GITHUB_REF', 'refs/heads/feature/mobile-live-completion'),
                           ('GITHUB_REPOSITORY', 'Abdul-Wasia/Abdul-Wasia'), ('DEPLOY_ENABLED', ''),
                           ('DEPLOY_REQUESTED', 'false'), ('BACKUP_MIGRATION_CONFIRMED', 'false'), ('CONFIRM_RELEASE_SHA', 'wrong')]:
            with self.assertRaises(ValueError):
                verify_intent({**good, key: value})

    def test_environment_must_have_real_reviewers_self_review_prevention_and_branch_policy(self):
        policy = {'protection_rules': [{'type': 'required_reviewers', 'reviewers': [{'id': 1}], 'prevent_self_review': True}],
                  'deployment_branch_policy': {'protected_branches': True}}
        verify_environment(policy)
        for bad in ({}, {**policy, 'protection_rules': []}, {**policy, 'deployment_branch_policy': {}},
                    {**policy, 'protection_rules': [{'type': 'required_reviewers', 'reviewers': [], 'prevent_self_review': True}]},
                    {**policy, 'protection_rules': [{'type': 'required_reviewers', 'reviewers': [{'id': 1}], 'prevent_self_review': False}]}):
            with self.assertRaises(ValueError):
                verify_environment(bad)

    def test_workflow_production_requires_checks_and_explicit_protected_manual_gate(self):
        workflow = yaml.load((ROOT / '.github/workflows/main_schoolsync.yml').read_text(encoding='utf-8'), Loader=yaml.BaseLoader)
        jobs = workflow['jobs']
        self.assertIn('github.event_name', workflow['concurrency']['group'])
        self.assertIn("github.event_name != 'workflow_dispatch'", workflow['concurrency']['cancel-in-progress'])
        self.assertEqual(jobs['production']['environment'], 'production')
        self.assertEqual(set(jobs['production']['needs']), {'backend', 'flutter', 'secrets'})
        for term in ('workflow_dispatch', 'refs/heads/main', 'SCHOOLSYNC_PRODUCTION_DEPLOYMENT_ENABLED', 'confirm_release_sha', 'backup_migration_confirmed'):
            self.assertIn(term, jobs['production']['if'])
        self.assertEqual(workflow['on']['workflow_dispatch']['inputs']['deploy_production']['default'], 'false')
        self.assertEqual(jobs['backend']['services']['mysql']['image'], 'mysql:8.4')
        android = next(step for step in jobs['flutter']['steps'] if step.get('uses', '').startswith('android-actions/setup-android'))
        self.assertNotIn('tools', android['with']['packages'].split())
        self.assertFalse(any('job.services' in value for value in jobs['backend']['env'].values()))
        sql_step = next(step for step in jobs['backend']['steps'] if '--existing-local-server' in step.get('run', ''))
        self.assertIn('job.services.mysql.ports[3306]', sql_step['env']['DB_PORT'])
        steps = jobs['production']['steps']
        gate = next(i for i, step in enumerate(steps) if 'verify_production_gate.py' in step.get('run', ''))
        login = next(i for i, step in enumerate(steps) if step.get('uses', '').startswith('azure/login'))
        self.assertLess(gate, login)
        self.assertFalse(any('database.migrate' in step.get('run', '') for step in steps))


@unittest.skipUnless(os.environ.get('SCHOOLSYNC_RELEASE_DB_TEST') == '1', 'Requires guarded disposable SQL runner.')
class ReleaseSafetySqlTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if Config.DB_HOST not in {'127.0.0.1', 'localhost', '::1'} or Config.DB_NAME != 'schoolsync_mobile_test':
            raise RuntimeError('Release SQL checks require the disposable loopback database.')

    @contextmanager
    def database(self):
        import app
        from database.hosted_demo import initialize
        name = 'schoolsync_test_' + uuid4().hex
        with get_db() as conn, conn.cursor() as cursor:
            cursor.execute(f'CREATE DATABASE `{name}` CHARACTER SET utf8mb4')
        try:
            with patch.object(Config, 'DB_NAME', name):
                with get_db() as conn, conn.cursor() as cursor:
                    initialize(cursor)
                    conn.commit()
                app.ensure_schema()
                yield name
        finally:
            with get_db() as conn, conn.cursor() as cursor:
                cursor.execute(f'DROP DATABASE `{name}`')

    def width(self):
        row = query("SHOW COLUMNS FROM otp_codes LIKE 'code'", fetch_one=True)
        row['Type'] = schema_readiness.metadata_text(row['Type'])
        return row

    def test_020_is_explicit_preserves_school_records_and_enables_read_only_startup(self):
        import app
        from database.hosted_demo import add_school
        with self.database() as name:
            with get_db() as conn, conn.cursor() as cursor:
                add_school(cursor, 'SAFEKEEP', 'Preserve Existing School', 18,
                           {role: secrets.token_urlsafe(24) for role in ('IT_Admin', 'Principal', 'FA', 'Finance', 'Teacher', 'Student')})
                cursor.execute('ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(6) NOT NULL')
                cursor.execute("INSERT INTO otp_codes (school_id,email,code,expires_at) VALUES (1,%s,%s,DATE_ADD(NOW(),INTERVAL 10 MINUTE))",
                               ('migration@example.test', '123456'))
                conn.commit()
            before = {table: query(f'SELECT COUNT(*) AS count FROM {table}', fetch_one=True)['count']
                      for table in ('schools', 'users', 'students', 'teachers', 'user_roles', 'otp_codes')}
            with self.assertRaises(schema_readiness.SchemaReadinessError):
                app.verify_runtime_schema(force=True)
            self.assertEqual(self.width()['Type'], 'varchar(6)')
            plan = migrate.plan_020(Config.DB_HOST, name)
            self.assertEqual(plan['action'], 'widen')
            result = migrate.apply_020(Config.DB_HOST, name, plan['approval_sha256'], True, True)
            self.assertEqual(result['status'], 'applied_and_verified')
            self.assertEqual(app.verify_runtime_schema(force=True)['status'], 'ready')
            self.assertEqual(before, {table: query(f'SELECT COUNT(*) AS count FROM {table}', fetch_one=True)['count'] for table in before})
            self.assertEqual(query('SELECT code FROM otp_codes LIMIT 1', fetch_one=True)['code'], '123456')

    def test_020_never_shrinks_wider_custom_storage_and_refuses_narrow_custom_attributes(self):
        with self.database() as name:
            query("ALTER TABLE otp_codes MODIFY code VARCHAR(128) NOT NULL COMMENT 'preserve this attribute'")
            plan = migrate.plan_020(Config.DB_HOST, name)
            self.assertEqual(plan['action'], 'already_satisfied')
            self.assertEqual(migrate.apply_020(Config.DB_HOST, name, plan['approval_sha256'], True, True)['status'], 'unchanged')
            self.assertEqual(self.width()['Type'], 'varchar(128)')
            for ddl in ("ALTER TABLE otp_codes MODIFY code VARCHAR(6) NOT NULL DEFAULT '000000'",
                        "ALTER TABLE otp_codes MODIFY code VARCHAR(6) NOT NULL COMMENT 'requires review'",
                        'ALTER TABLE otp_codes MODIFY code VARCHAR(6) CHARACTER SET latin1 COLLATE latin1_swedish_ci NOT NULL'):
                query(ddl)
                plan = migrate.plan_020(Config.DB_HOST, name)
                self.assertEqual(plan['action'], 'blocked')
                with self.assertRaises(migrate.MigrationError):
                    migrate.apply_020(Config.DB_HOST, name, plan['approval_sha256'], True, True)
                self.assertEqual(self.width()['Type'], 'varchar(6)')

    def test_020_rejects_stale_plans_and_concurrent_migration_runners(self):
        with self.database() as name:
            query('ALTER TABLE otp_codes MODIFY code VARCHAR(6) NOT NULL')
            plan = migrate.plan_020(Config.DB_HOST, name)
            query('ALTER TABLE otp_codes MODIFY code VARCHAR(8) NOT NULL')
            with self.assertRaises(migrate.MigrationError):
                migrate.apply_020(Config.DB_HOST, name, plan['approval_sha256'], True, True)
            self.assertEqual(self.width()['Type'], 'varchar(8)')
            plan = migrate.plan_020(Config.DB_HOST, name)
            lock = 'schoolsync_migrate_' + hashlib.sha256(name.encode()).hexdigest()[:32]
            with get_db() as owner, owner.cursor() as cursor:
                cursor.execute('SELECT GET_LOCK(%s,0)', (lock,))
                self.assertEqual(cursor.fetchone()[0], 1)
                with self.assertRaises(migrate.MigrationError):
                    migrate.apply_020(Config.DB_HOST, name, plan['approval_sha256'], True, True)
                cursor.execute('SELECT RELEASE_LOCK(%s)', (lock,))
                cursor.fetchone()

    def test_runtime_readiness_succeeds_with_select_only_permissions(self):
        with self.database() as name:
            user = 'runtime_' + uuid4().hex[:12]
            credential = secrets.token_urlsafe(24)
            with get_db() as conn, conn.cursor() as cursor:
                cursor.execute(f"CREATE USER '{user}'@'%' IDENTIFIED BY %s", (credential,))
                cursor.execute(f"GRANT SELECT ON `{name}`.* TO '{user}'@'%'")
            try:
                with patch.multiple(Config, DB_USER=user, DB_PASSWORD=credential):
                    self.assertEqual(schema_readiness.check_schema()['status'], 'ready')
            finally:
                with get_db() as conn, conn.cursor() as cursor:
                    cursor.execute(f"DROP USER '{user}'@'%'")
