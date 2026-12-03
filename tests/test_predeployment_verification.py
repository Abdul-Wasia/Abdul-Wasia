"""Predeployment checks: all writes are restricted to a disposable loopback DB."""
import os
from pathlib import Path
import secrets
import unittest
from unittest.mock import patch
from uuid import uuid4

from config import Config
from database.connection import get_db, query
from database.hosted_demo import ROSTER, add_school
from routes.mobile_routes import MODULES
from routes.role_access import ROLE_DASHBOARDS


@unittest.skipUnless(os.environ.get('SCHOOLSYNC_MOBILE_DB_TEST') == '1', 'Run tests/run_mobile_checks.py --predeployment')
class PredeploymentVerificationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if Config.DB_HOST != '127.0.0.1' or Config.DB_NAME != 'schoolsync_mobile_test':
            raise RuntimeError('Verification requires the disposable runner database.')
        from app import app
        cls.app = app
        cls.passwords = {role: secrets.token_urlsafe(24) for role in ROSTER}
        with get_db() as conn, conn.cursor() as cursor:
            cls.school = add_school(cursor, 'PRECHECK', 'Predeployment Test School', 18, cls.passwords)
            cls.foreign = add_school(cursor, 'PREOTHER', 'Other Verification School', 18,
                                     {role: secrets.token_urlsafe(24) for role in ROSTER})
            conn.commit()

    def browser_login(self, role):
        client = self.app.test_client()
        response = client.get('/login', base_url='https://localhost')
        self.assertEqual(response.status_code, 200)
        self.assertIn('text/html', response.content_type)
        self.assertIn('Secure', response.headers.get('Set-Cookie', ''))
        with client.session_transaction(base_url='https://localhost') as session:
            csrf = session['_csrf_token']
        response = client.post('/login', base_url='https://localhost', data={
            'school_code': 'PRECHECK', 'username': ROSTER[role][0],
            'password': self.passwords[role], 'csrf_token': csrf})
        self.assertEqual(response.status_code, 302)
        return client

    def test_all_original_role_views_still_render_html_in_production_mode(self):
        from flask import url_for
        with patch.dict(self.app.config, TESTING=False, SESSION_COOKIE_SECURE=True):
            for role in ROSTER:
                client = self.browser_login(role)
                for key, module in MODULES.items():
                    if module.hidden or role not in module.roles or module.endpoint.startswith('mobile.'):
                        continue
                    with self.app.test_request_context():
                        url = url_for(module.endpoint)
                    with self.subTest(role=role, module=key):
                        response = client.get(url, base_url='https://localhost')
                        self.assertEqual(response.status_code, 200)
                        if module.endpoint != 'get_notifications':
                            self.assertIn('text/html', response.content_type)
                api = client.get('/api/mobile/v1/modules', base_url='https://localhost')
                self.assertEqual(api.status_code, 200)
                self.assertEqual(api.json['user']['user_type'], role)
                with self.app.test_request_context():
                    dashboard = url_for(ROLE_DASHBOARDS[role])
                response = client.get(dashboard, base_url='https://localhost')
                self.assertIn('text/html', response.content_type)

    def test_browser_catalog_ajax_and_permission_contracts_remain_school_scoped(self):
        with patch.dict(self.app.config, TESTING=False, SESSION_COOKIE_SECURE=True):
            client = self.browser_login('Student')
            own = query('SELECT id FROM grades WHERE school_id=%s', (self.school,), fetch_one=True)['id']
            foreign = query('SELECT id FROM grades WHERE school_id=%s', (self.foreign,), fetch_one=True)['id']
            self.assertIsInstance(client.get('/api/grades', base_url='https://localhost').json, list)
            self.assertTrue(client.get(f'/api/sections/{own}', base_url='https://localhost').json)
            self.assertEqual(client.get(f'/api/sections/{foreign}', base_url='https://localhost').json, [])
            self.assertEqual(client.get(f'/api/subjects/{foreign}', base_url='https://localhost').json, [])
            self.assertEqual(client.get('/admin/users', base_url='https://localhost').status_code, 302)
            self.assertEqual(client.get('/api/mobile/v1/modules/accounts', base_url='https://localhost').status_code, 403)

    def test_role_revocation_and_csrf_checks_apply_without_testing_bypass(self):
        with patch.dict(self.app.config, TESTING=False, SESSION_COOKIE_SECURE=True):
            client = self.browser_login('Teacher')
            teacher = query('SELECT id FROM users WHERE school_id=%s AND username=%s',
                            (self.school, ROSTER['Teacher'][0]), fetch_one=True)['id']
            query("INSERT INTO user_roles (user_id,school_id,user_type) VALUES (%s,%s,'FA')", (teacher, self.school))
            with client.session_transaction(base_url='https://localhost') as session:
                csrf = session['_csrf_token']
            switched = client.post('/api/auth/switch-role', base_url='https://localhost', json={'role': 'FA'}, headers={'X-CSRFToken': csrf})
            self.assertEqual(switched.status_code, 200)
            query("DELETE FROM user_roles WHERE user_id=%s AND school_id=%s AND user_type='FA'", (teacher, self.school))
            self.assertEqual(client.get('/api/mobile/v1/modules/course-assignment', base_url='https://localhost').status_code, 401)
            admin = self.browser_login('IT_Admin')
            self.assertEqual(admin.post('/admin/create-grade', base_url='https://localhost', data={'name': 'Must not create'}).status_code, 400)
            self.assertIsNone(query('SELECT id FROM grades WHERE school_id=%s AND name=%s', (self.school, 'Must not create'), fetch_one=True))

    def test_exact_020_sql_preserves_rows_and_hashes_across_character_sets(self):
        migration = Path(__file__).resolve().parents[1] / 'database' / 'migrations' / '020_otp_hash_storage.sql'
        sql = '\n'.join(line for line in migration.read_text(encoding='utf-8').splitlines() if not line.lstrip().startswith('--')).strip()
        self.assertEqual(sql, 'ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(64) NOT NULL;')
        for charset in ('utf8mb4', 'latin1'):
            name = 'schoolsync_predeploy_' + uuid4().hex
            with get_db() as conn, conn.cursor() as cursor:
                cursor.execute(f'CREATE DATABASE `{name}` CHARACTER SET {charset}')
            try:
                with patch.object(Config, 'DB_NAME', name), get_db() as conn, conn.cursor(dictionary=True) as cursor:
                    cursor.execute('CREATE TABLE otp_codes (id INT PRIMARY KEY, code VARCHAR(6) NOT NULL, notes VARCHAR(30)) ENGINE=InnoDB')
                    cursor.execute('INSERT INTO otp_codes VALUES (1,%s,%s)', ('123456', 'preserve companion field'))
                    conn.commit()
                    cursor.execute(sql)
                    cursor.execute('SELECT * FROM otp_codes WHERE id=1')
                    self.assertEqual(cursor.fetchone(), {'id': 1, 'code': '123456', 'notes': 'preserve companion field'})
                    digest = 'a' * 64
                    cursor.execute('INSERT INTO otp_codes VALUES (2,%s,%s)', (digest, 'hash storage'))
                    conn.commit()
                    cursor.execute(sql)
                    cursor.execute('SELECT code FROM otp_codes WHERE id=2')
                    self.assertEqual(cursor.fetchone()['code'], digest)
                    cursor.execute("SHOW COLUMNS FROM otp_codes LIKE 'code'")
                    column_type = cursor.fetchone()['Type']
                    if isinstance(column_type, (bytes, bytearray)):
                        column_type = column_type.decode('utf-8')
                    self.assertEqual(column_type.lower(), 'varchar(64)')
            finally:
                with get_db() as conn, conn.cursor() as cursor:
                    cursor.execute(f'DROP DATABASE `{name}`')
