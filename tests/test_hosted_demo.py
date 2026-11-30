"""Opt-in smoke test: creates and removes its own randomly named local database."""
import io
import os
import secrets
import tempfile
import unittest
from unittest.mock import patch
from uuid import uuid4
from pypdf import PdfWriter

from config import Config
from database.connection import get_db, query
from database.hosted_demo import ROSTER, initialize, add_school


@unittest.skipUnless(os.getenv('SCHOOLSYNC_DEMO_DB_TEST') == '1', 'requires disposable database privileges')
class HostedDemoTest(unittest.TestCase):
    def test_fresh_multischool_demo(self):
        self.assertIn(Config.DB_HOST, ('localhost', '127.0.0.1', '::1'))
        name = 'schoolsync_test_' + uuid4().hex
        with get_db() as control, control.cursor() as cursor:
            cursor.execute(f'CREATE DATABASE `{name}` CHARACTER SET utf8mb4')
            self.addCleanup(self.drop_test_db, name)
        with patch.object(Config, 'DB_NAME', name):
            with get_db() as conn, conn.cursor() as cursor:
                initialize(cursor)
                conn.commit()
            from app import app, ensure_schema
            ensure_schema()
            passwords = {r: secrets.token_urlsafe(24) for r in ROSTER}
            with get_db() as conn, conn.cursor() as cursor:
                oak = add_school(cursor, 'OAK', 'Oak Academy', 18, passwords)
                pine_passwords = {r: secrets.token_urlsafe(24) for r in ROSTER}
                pine = add_school(cursor, 'PINE', 'Pine School', 15, pine_passwords)
                conn.commit()
            def login(role):
                client = app.test_client()
                client.get('/login')
                with client.session_transaction() as sess:
                    token = sess['_csrf_token']
                res = client.post('/login', data={'school_code':'OAK', 'username':ROSTER[role][0],
                                  'password':passwords[role], 'csrf_token':token})
                self.assertEqual(res.status_code, 302, role)
                self.assertEqual(client.get(res.location).status_code, 200, role)
                return client, token
            clients = {role: login(role) for role in ROSTER}
            admin, _ = clients['IT_Admin']
            self.assertEqual(admin.get(f'/api/schools/{pine}').status_code, 404)
            self.assertEqual(admin.get(f'/api/schools/{oak}').status_code, 200)
            fa, token = clients['FA']
            self.assertEqual(fa.post('/fa/timetable', data={'action':'generate','csrf_token':token}).status_code, 302)
            draft = query('SELECT id,unplaced_count FROM timetable_generation_drafts WHERE school_id=%s',(oak,), fetch_one=True)
            self.assertEqual(draft['unplaced_count'], 0)
            fa.post('/fa/timetable', data={'action':'publish','draft_id':draft['id'],'csrf_token':token})
            student, _ = clients['Student']
            self.assertIn(b'Mathematics', student.get('/student/timetable').data)
            teacher, token = clients['Teacher']
            with tempfile.TemporaryDirectory() as directory, patch.dict(app.config, PRIVATE_MATERIALS_FOLDER=directory):
                pdf = io.BytesIO()
                writer = PdfWriter()
                writer.add_blank_page(width=300, height=300)
                writer.write(pdf)
                pdf.seek(0)
                res = teacher.post('/teacher/course/1/1/upload-material', data={'title':'Practice sheet',
                    'csrf_token':token, 'file':(pdf, 'practice.pdf')})
                self.assertEqual(res.status_code, 200, res.get_json())
                self.assertTrue(os.listdir(directory))
            query('UPDATE schools SET subscription_expires_on=DATE_SUB(CURDATE(),INTERVAL 1 DAY) WHERE id=%s',(pine,))
            expired = app.test_client()
            expired.get('/login')
            with expired.session_transaction() as sess:
                token = sess['_csrf_token']
            res = expired.post('/api/auth/login', json={'school_code':'PINE','username':'teacher',
                               'password':pine_passwords['Teacher']},headers={'X-CSRFToken':token})
            self.assertEqual(res.status_code, 403)

    @staticmethod
    def drop_test_db(name):
        with get_db() as conn, conn.cursor() as cursor:
            cursor.execute(f'DROP DATABASE `{name}`')
