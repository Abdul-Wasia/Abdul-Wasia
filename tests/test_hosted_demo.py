"""Opt-in smoke test: creates and removes its own randomly named local database."""
import io
import os
import secrets
import tempfile
import unittest
from contextlib import contextmanager
from unittest.mock import patch
from uuid import uuid4
from pypdf import PdfWriter

from config import Config
from database.connection import get_db, query
from database.hosted_demo import ROSTER, initialize, add_school


@unittest.skipUnless(os.getenv('SCHOOLSYNC_DEMO_DB_TEST') == '1', 'requires disposable database privileges')
class HostedDemoTest(unittest.TestCase):
    @contextmanager
    def database(self):
        name = 'schoolsync_test_' + uuid4().hex
        if Config.DB_BACKEND == 'postgresql':
            import psycopg
            from urllib.parse import urlsplit, urlunsplit
            uri = urlsplit(Config.DATABASE_URL)
            self.assertIn(uri.hostname, ('localhost', '127.0.0.1', '::1'))
            with psycopg.connect(Config.DATABASE_URL, autocommit=True) as control:
                control.execute(f'CREATE DATABASE {name}')
                try:
                    with patch.object(Config, 'DATABASE_URL', urlunsplit(uri._replace(path='/' + name))):
                        yield
                finally:
                    control.execute(f'DROP DATABASE {name}')
            return
        self.assertIn(Config.DB_HOST, ('localhost', '127.0.0.1', '::1'))
        with get_db() as control, control.cursor() as cursor:
            cursor.execute(f'CREATE DATABASE `{name}` CHARACTER SET utf8mb4')
            self.addCleanup(self.drop_test_db, name)
        with patch.object(Config, 'DB_NAME', name):
            yield

    def test_fresh_multischool_demo(self):
        with self.database():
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
            if Config.DB_BACKEND == 'postgresql':
                self.check_postgres_api(clients, oak, pine)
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
            if Config.DB_BACKEND == 'mysql' and os.getenv('SCHOOLSYNC_IMPORT_TEST_URL'):
                self.check_snapshot(oak, passwords['Teacher'])

    def check_snapshot(self, oak, password):
        from database.import_mysql import copy_snapshot
        from database.migrate_postgres import migrate
        from database.connection import check_password
        import psycopg
        with get_db() as source, patch.object(Config, 'DB_BACKEND', 'postgresql'), patch.object(Config,'DATABASE_URL',os.environ['SCHOOLSYNC_IMPORT_TEST_URL']), self.database():
            with psycopg.connect(Config.DATABASE_URL) as dest:
                counts = copy_snapshot(source,dest)
                self.assertEqual(counts['schools'],3)
                self.assertEqual(counts['users'],12)
                migrate(dest)  # no-op, preserves imported IDs and rows
                self.assertTrue(check_password(password,dest.execute("SELECT password FROM users WHERE school_id=%s AND username='teacher'",(oak,)).fetchone()[0]))
                self.assertGreater(dest.execute("INSERT INTO schools (name,code) VALUES ('Third','THIRD') RETURNING id").fetchone()[0],3)
                source.rollback()
                with self.assertRaisesRegex(ValueError,'empty schema'):
                    copy_snapshot(source,dest)

    def check_postgres_api(self, clients, oak, pine):
        admin, token = clients['IT_Admin']
        headers = {'X-CSRFToken':token}
        for path in ('grades','courses','timetable','timetable/settings','exam-schedule','exam-results','attendance','fees',
                     'notifications','admissions','payroll','library','announcements','documents','certificates','report-cards/1'):
            response = admin.get('/api/'+path)
            if response.status_code != 200:
                raise AssertionError(f'{path}: {response.status_code}')
        case = self
        def post(path, payload):
            return admin.post('/api/'+path,json=payload,headers=headers)
        case.assertEqual(post('grades',{'name':'API Grade'}).status_code,201)
        grade = query('SELECT id FROM grades WHERE school_id=%s AND name=%s',(oak,'API Grade'),fetch_one=True)['id']
        case.assertEqual(post('sections',{'grade_id':grade,'name':'A'}).status_code,201)
        foreign = query('SELECT id FROM grades WHERE school_id=%s',(pine,),fetch_one=True)['id']
        case.assertEqual(post('sections',{'grade_id':foreign,'name':'Outside'}).status_code,404)
        student = query('SELECT user_id FROM students WHERE school_id=%s',(oak,),fetch_one=True)['user_id']
        teacher = query('SELECT user_id FROM teachers WHERE school_id=%s',(oak,),fetch_one=True)['user_id']
        course = {'grade':'Grade 8','section':'A','subject':'Mathematics','teacher_id':teacher}
        case.assertEqual(post('courses/assign',course).status_code,200)
        for status in ['Present','Absent']:
            case.assertEqual(post('attendance/save',dict(course,student_user_id=student,status=status)).status_code,200)
        case.assertEqual(admin.get('/api/attendance').json[0]['status'],'Absent')
        case.assertEqual(post('library',{'title':'River','author':'Sam'}).status_code,201)
        case.assertEqual(post('exam-schedule',dict(course,exam_type='Quiz',exam_date='2030-01-01',start_minute=540)).status_code,201)
        case.assertEqual(post('documents',dict(course,title='Demo',file_name='test.pdf',file_path='fixture/test.pdf')).status_code,201)
        charge = post('fees/charge',{'student_user_id':student,'amount_minor':400,'title':'Books','due_date':'2030-01-01'})
        case.assertEqual(charge.status_code,201)
        case.assertEqual(post('fees/payment',{'charge_id':charge.json['charge_id'],'amount_minor':400,'payment_date':'2030-01-01'}).status_code,200)
        case.assertEqual(post('payroll/run',{'month':'2030-01','teacher_id':teacher,'amount_minor':10000}).status_code,201)
        pupil, pupil_token = clients['Student']
        case.assertNotEqual(pupil.post('/api/grades',json={'name':'Denied'},headers={'X-CSRFToken':pupil_token}).status_code,201)
        case.assertIsNone(query('SELECT id FROM grades WHERE name=%s',('Denied',),fetch_one=True))
        # Exercise the joined DELETE dialect and prove a foreign tenant predicate blocks it.
        assignment = query('SELECT st.id FROM subject_teachers st JOIN teachers t ON t.id=st.teacher_id WHERE t.school_id=%s',(pine,),fetch_one=True)['id']
        delete_sql = 'DELETE st FROM subject_teachers st JOIN teachers t ON t.id=st.teacher_id WHERE st.id=%s AND t.school_id=%s'
        from database.connection import transaction
        case.assertFalse(transaction([(delete_sql,(assignment,oak))], require_affected_rows=True))
        case.assertTrue(transaction([(delete_sql,(assignment,pine))], require_affected_rows=True))
        case.assertIsNone(query('SELECT id FROM subject_teachers WHERE id=%s',(assignment,),fetch_one=True))
        from database.manage_schools import create_super_admin
        platform_password = secrets.token_urlsafe(24)
        case.assertTrue(create_super_admin('platform_test',platform_password))
        platform = admin.application.test_client()
        platform.get('/login')
        with platform.session_transaction() as sess:
            csrf = sess['_csrf_token']
        case.assertEqual(platform.post('/login',data={'school_code':'OAK','username':'platform_test','password':platform_password,'csrf_token':csrf}).status_code,302)
        case.assertGreaterEqual(len(platform.get('/api/schools').get_json()),3)

    @staticmethod
    def drop_test_db(name):
        with get_db() as conn, conn.cursor() as cursor:
            cursor.execute(f'DROP DATABASE `{name}`')
