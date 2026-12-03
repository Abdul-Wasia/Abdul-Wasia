"""Real SQL/mobile/browser consistency tests; only run via disposable runner."""
import io
import os
import secrets
import tempfile
import unittest
from datetime import date
from unittest.mock import patch

from database.connection import get_db, query
from database.hosted_demo import ROSTER, add_school
from routes.mobile_routes import MODULES, FILES


@unittest.skipUnless(os.environ.get('SCHOOLSYNC_MOBILE_DB_TEST') == '1', 'run tests/run_mobile_checks.py')
class MobileApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from app import app
        from config import Config
        if Config.DB_HOST != '127.0.0.1' or Config.DB_NAME != 'schoolsync_mobile_test':
            raise RuntimeError('Mobile tests require the disposable loopback database.')
        cls.app = app
        cls.app.config['TESTING'] = True
        cls.passwords = {role: secrets.token_urlsafe(24) for role in ROSTER}
        with get_db() as conn, conn.cursor() as cursor:
            cls.school = add_school(cursor, 'MOBILE', 'Mobile Test School', 18, cls.passwords)
            cls.foreign = add_school(cursor, 'OTHER', 'Other Test School', 18,
                                     {role: secrets.token_urlsafe(24) for role in ROSTER})
            conn.commit()
        cls.student = query('SELECT * FROM students WHERE school_id=%s', (cls.school,), fetch_one=True)
        cls.teacher = query('SELECT * FROM teachers WHERE school_id=%s', (cls.school,), fetch_one=True)
        cls.subject = query('SELECT id,grade_id FROM subjects WHERE grade_id IN (SELECT id FROM grades WHERE school_id=%s)', (cls.school,), fetch_one=True)

    def login(self, role):
        client = self.app.test_client()
        bootstrap = client.get('/api/auth/session')
        self.assertEqual(bootstrap.status_code, 200)
        response = client.post('/api/auth/login', json={
            'school_code': 'MOBILE', 'username': ROSTER[role][0], 'password': self.passwords[role],
        }, headers={'X-CSRFToken': bootstrap.json['csrf_token']})
        self.assertEqual(response.status_code, 200, response.get_json())
        self.assertNotEqual(response.headers['X-CSRFToken'], bootstrap.json['csrf_token'])
        return client

    def post(self, client, module, action, data, multipart=False):
        with client.session_transaction() as sess:
            token = sess['_csrf_token']
        kwargs = {'data' if multipart else 'json': data, 'headers': {'X-CSRFToken': token}}
        return client.post(f'/api/mobile/v1/modules/{module}/actions/{action}', **kwargs)

    def test_all_roles_have_readable_live_modules(self):
        for role in ROSTER:
            client = self.login(role)
            catalog = client.get('/api/mobile/v1/modules')
            self.assertEqual(catalog.status_code, 200)
            self.assertEqual(catalog.json['user']['user_type'], role)
            for module in catalog.json['modules']:
                with self.subTest(role=role, module=module['id']):
                    response = client.get('/api/mobile/v1/modules/' + module['id'])
                    self.assertEqual(response.status_code, 200, response.get_json())
                    self.assertTrue(response.is_json)
                    self.assertEqual(response.headers['Cache-Control'], 'no-store')

    def test_registry_only_references_real_decorated_endpoints(self):
        for module in MODULES.values():
            self.assertIn(module.endpoint, self.app.view_functions)
            for action in module.actions.values():
                self.assertIn(action.endpoint, self.app.view_functions)
        for endpoint, _, _ in FILES.values():
            self.assertIn(endpoint, self.app.view_functions)

    def test_csrf_auth_role_revocation_and_school_guards(self):
        anonymous = self.app.test_client()
        self.assertEqual(anonymous.get('/api/mobile/v1/modules').status_code, 401)
        self.assertEqual(anonymous.post('/api/auth/login', json={'username': 'admin', 'password': 'no'}).status_code, 400)
        client = self.login('Student')
        self.assertEqual(client.get('/api/mobile/v1/modules/accounts').status_code, 403)
        self.assertEqual(self.post(client, 'notices', 'create', {'title': 'Denied', 'content': 'Denied'}).status_code, 403)
        for path in ('attendance', 'courses', 'exam-results', 'certificates', 'report-cards/1'):
            self.assertEqual(client.get('/api/' + path).status_code, 403)
        query('UPDATE users SET is_active=0 WHERE id=%s', (self.student['user_id'],))
        try:
            self.assertEqual(client.get('/api/mobile/v1/modules').status_code, 401)
        finally:
            query('UPDATE users SET is_active=1 WHERE id=%s', (self.student['user_id'],))

    def test_native_notice_write_is_visible_on_website_and_same_school(self):
        client = self.login('IT_Admin')
        title = 'Mobile notice ' + secrets.token_hex(5)
        response = self.post(client, 'notices', 'create', {'title': title, 'content': 'Shared school notice',
            'category': 'Academic', 'priority': 'Normal', 'target_role': 'All'})
        self.assertEqual(response.status_code, 200, response.json)
        self.assertIn(title.encode(), client.get('/notices/').data)
        record = query('SELECT school_id FROM announcements WHERE title=%s', (title,), fetch_one=True)
        self.assertEqual(record['school_id'], self.school)
        import json
        accounts = json.dumps(client.get('/api/mobile/v1/modules/accounts').json['data'])
        self.assertNotIn('"password"', accounts)
        self.assertNotIn(self.passwords['Student'], accounts)

    def test_fee_payment_updates_original_student_fee_table(self):
        client = self.login('Finance')
        response = self.post(client, 'fees', 'paid', {'student_id': self.student['id'], 'month_year': '2026-12'})
        self.assertEqual(response.status_code, 200, response.json)
        self.assertEqual(query('SELECT status FROM student_fees WHERE student_id=%s AND month_year=%s',
                               (self.student['id'], '2026-12'), fetch_one=True)['status'], 'Paid')
        foreign = query('SELECT id FROM students WHERE school_id=%s', (self.foreign,), fetch_one=True)
        denied = self.post(client, 'fees', 'paid', {'student_id': foreign['id'], 'month_year': '2026-12'})
        self.assertEqual(denied.status_code, 409)
        self.assertIsNone(query('SELECT id FROM student_fees WHERE student_id=%s', (foreign['id'],), fetch_one=True))

    def test_course_assignment_file_submission_and_grading_share_web_records(self):
        teacher = self.login('Teacher')
        student = self.login('Student')
        args = {'subject_id': self.subject['id'], 'section_id': self.student['section_id']}
        response = self.post(teacher, 'teacher-course', 'assignment', dict(args, title='Native test assignment',
            instructions='Explain fractions.', due_date='2030-01-01', total_marks='20'))
        self.assertEqual(response.status_code, 200, response.json)
        assignment = query('SELECT id FROM assignments WHERE teacher_id=%s ORDER BY id DESC LIMIT 1', (self.teacher['id'],), fetch_one=True)
        with tempfile.TemporaryDirectory() as directory, patch.dict(self.app.config, PRIVATE_SUBMISSIONS_FOLDER=directory):
            response = self.post(student, 'my-assignments', 'submit', {'assignment_id': str(assignment['id']),
                'text_response': 'One half plus one half is one.', 'file': (io.BytesIO(b'%PDF-1.7 synthetic'), 'work.pdf')}, multipart=True)
            self.assertEqual(response.status_code, 200, response.json)
            submission = query('SELECT id FROM submissions WHERE assignment_id=%s AND student_id=%s',
                               (assignment['id'], self.student['id']), fetch_one=True)
            response = self.post(teacher, 'submissions', 'grade', {'submission_id': submission['id'], 'marks': '18', 'feedback': 'Good reasoning'})
            self.assertEqual(response.status_code, 200, response.json)
            self.assertEqual(float(query('SELECT marks_obtained FROM submissions WHERE id=%s', (submission['id'],), fetch_one=True)['marks_obtained']), 18)
            file_response = student.get(f"/api/mobile/v1/files/student-submission?submission_id={submission['id']}")
            self.assertEqual(file_response.status_code, 200)
            self.assertIn(b'%PDF', file_response.data)
            file_response.close()
            self.assertEqual(student.get(f"/api/mobile/v1/files/teacher-submission?submission_id={submission['id']}").status_code, 403)
        foreign_subject = query('SELECT id FROM subjects WHERE grade_id IN (SELECT id FROM grades WHERE school_id=%s)', (self.foreign,), fetch_one=True)
        denied = teacher.get(f"/api/mobile/v1/modules/teacher-course?subject_id={foreign_subject['id']}&section_id={self.student['section_id']}")
        self.assertEqual(denied.status_code, 409)

    def test_library_atomic_issue_return_and_foreign_book_denial(self):
        client = self.login('IT_Admin')
        title = 'Mobile Book ' + secrets.token_hex(4)
        response = self.post(client, 'library', 'add', {'title': title, 'author': 'Test Author', 'total_copies': '1'})
        self.assertEqual(response.status_code, 200, response.json)
        book = query('SELECT id FROM library_books WHERE school_id=%s AND title=%s', (self.school, title), fetch_one=True)
        issue = {'book_id': book['id'], 'recipient_type': 'Student', 'student_id': self.student['id'], 'due_date': '2030-01-01'}
        self.assertEqual(self.post(client, 'library', 'issue', issue).status_code, 200)
        self.assertEqual(self.post(client, 'library', 'issue', issue).status_code, 409)
        loan = query('SELECT id FROM library_issues WHERE book_id=%s', (book['id'],), fetch_one=True)
        self.assertEqual(self.post(client, 'circulation', 'return', {'issue_id': loan['id']}).status_code, 200)
        self.assertEqual(query('SELECT available_copies FROM library_books WHERE id=%s', (book['id'],), fetch_one=True)['available_copies'], 1)

    def test_role_switch_uses_assignments_and_clears_unassigned_access(self):
        client = self.login('Teacher')
        with client.session_transaction() as sess:
            token = sess['_csrf_token']
        denied = client.post('/api/auth/switch-role', json={'role': 'Finance'}, headers={'X-CSRFToken': token})
        self.assertEqual(denied.status_code, 400)
        query('INSERT INTO user_roles (user_id,school_id,user_type) VALUES (%s,%s,%s)',
              (self.teacher['user_id'], self.school, 'FA'))
        try:
            response = client.post('/api/auth/switch-role', json={'role': 'FA'}, headers={'X-CSRFToken': token})
            self.assertEqual(response.status_code, 200)
            self.assertEqual(client.get('/api/mobile/v1/modules/course-assignment').status_code, 200)
            self.assertEqual(client.get('/api/mobile/v1/modules/my-salary').status_code, 403)
        finally:
            query("DELETE FROM user_roles WHERE user_id=%s AND user_type='FA'", (self.teacher['user_id'],))

    def test_json_errors_never_follow_login_redirects(self):
        client = self.login('Student')
        with client.session_transaction() as sess:
            sess['last_active'] = '2020-01-01T00:00:00'
        response = client.get('/api/mobile/v1/modules')
        self.assertEqual(response.status_code, 401)
        self.assertTrue(response.is_json)

    def test_analytics_denies_foreign_grade(self):
        client = self.login('Principal')
        grade = query('SELECT id FROM grades WHERE school_id=%s', (self.foreign,), fetch_one=True)
        response = client.get(f"/api/mobile/v1/modules/analytics?grade_id={grade['id']}")
        self.assertEqual(response.status_code, 404)

    def test_homework_authoring_submission_grading_and_attachment(self):
        teacher = self.login('Teacher')
        student = self.login('Student')
        response = self.post(teacher, 'teacher-homework', 'create', {
            'subject_id': self.subject['id'], 'section_id': self.student['section_id'],
            'title': 'Mobile homework', 'instructions': 'Explain a ratio.', 'due_date': '2030-01-01', 'total_marks': '10'})
        self.assertEqual(response.status_code, 200, response.json)
        work = response.json['homework_id']
        with tempfile.TemporaryDirectory() as directory, patch.dict(self.app.config, PRIVATE_SUBMISSIONS_FOLDER=directory):
            submitted = self.post(student, 'homework', 'submit', {'homework_id': str(work), 'text_response': 'Two to one',
                'file': (io.BytesIO(b'%PDF-1.7 homework'), 'homework.pdf')}, multipart=True)
            self.assertEqual(submitted.status_code, 200, submitted.json)
            submission = query('SELECT id FROM homework_submissions WHERE homework_id=%s AND student_id=%s',
                               (work, self.student['id']), fetch_one=True)['id']
            graded = self.post(teacher, 'teacher-homework', 'grade', {'submission_id': submission, 'marks': '9'})
            self.assertEqual(graded.status_code, 200, graded.json)
            excessive = self.post(teacher, 'teacher-homework', 'grade', {'submission_id': submission, 'marks': '11'})
            self.assertEqual(excessive.status_code, 400)
            self.assertEqual(float(query('SELECT marks_obtained FROM homework_submissions WHERE id=%s', (submission,), fetch_one=True)['marks_obtained']), 9)
            attached = student.get(f'/api/mobile/v1/files/homework-submission?submission_id={submission}')
            self.assertEqual(attached.status_code, 200)
            attached.close()
            self.assertEqual(self.post(student, 'teacher-homework', 'grade', {'submission_id': submission, 'marks': '10'}).status_code, 403)

    def test_student_document_upload_and_certificate_qr_payload(self):
        admin = self.login('IT_Admin')
        with tempfile.TemporaryDirectory() as directory, patch.dict(self.app.config, PRIVATE_DOCUMENTS_FOLDER=directory):
            result = self.post(admin, 'verification', 'upload', {'student_id': str(self.student['id']),
                'document_type': 'ID Proof', 'document': (io.BytesIO(b'%PDF-1.7 record'), 'id.pdf')}, multipart=True)
            self.assertEqual(result.status_code, 200, result.json)
            record = query('SELECT id FROM document_verification WHERE student_id=%s ORDER BY id DESC LIMIT 1',
                           (self.student['id'],), fetch_one=True)
            document = admin.get(f"/api/mobile/v1/files/student-document?doc_id={record['id']}")
            self.assertEqual(document.status_code, 200)
            document.close()
        issued = self.post(admin, 'student-document', 'certificate', {'student_id': self.student['id'], 'type': 'Bonafide'})
        self.assertEqual(issued.status_code, 200, issued.json)
        self.assertIn('/verify/certificate/', issued.json['data']['verification_url'])
        self.assertTrue(query('SELECT id FROM student_certificates WHERE student_id=%s', (self.student['id'],), fetch_one=True))

    def test_mobile_password_recovery_hashes_otp_and_requires_verification(self):
        client = self.app.test_client()
        token = client.get('/api/auth/session').json['csrf_token']
        headers = {'X-CSRFToken': token}
        email = 'recovery-mobile@example.test'
        query('UPDATE users SET email=%s WHERE id=%s', (email, self.teacher['user_id']))
        with patch('routes.api_routes.send_otp_email', return_value=True), patch('routes.api_routes._generate_otp', return_value='683912'):
            response = client.post('/api/auth/forgot-password', json={'school_code': 'MOBILE', 'email': email}, headers=headers)
        self.assertEqual(response.status_code, 200, response.json)
        stored = query('SELECT code FROM otp_codes WHERE email=%s AND school_id=%s ORDER BY id DESC LIMIT 1', (email, self.school), fetch_one=True)
        self.assertNotEqual(stored['code'], '683912')
        self.assertEqual(client.post('/api/auth/reset-password', json={'password': 'NewPassword123', 'confirm_password': 'NewPassword123'}, headers=headers).status_code, 400)
        self.assertEqual(client.post('/api/auth/verify-otp', json={'otp': '683912'}, headers=headers).status_code, 200)
        password = secrets.token_urlsafe(24)
        self.assertEqual(client.post('/api/auth/reset-password', json={'password': password, 'confirm_password': password}, headers=headers).status_code, 200)
        self.passwords['Teacher'] = password
        self.login('Teacher')

    def test_platform_school_context_is_explicit_and_reversible(self):
        from database.manage_schools import create_super_admin
        password = secrets.token_urlsafe(24)
        self.assertTrue(create_super_admin('mobile_platform', password))
        client = self.app.test_client()
        token = client.get('/api/auth/session').json['csrf_token']
        login = client.post('/api/auth/login', json={'school_code': 'PLATFORM', 'username': 'mobile_platform', 'password': password}, headers={'X-CSRFToken': token})
        self.assertEqual(login.status_code, 200, login.json)
        modules = client.get('/api/mobile/v1/modules').json['modules']
        self.assertEqual({m['id'] for m in modules}, {'platform-schools', 'platform-reports', 'platform-activity'})
        self.assertEqual(client.get('/api/mobile/v1/modules/accounts').status_code, 403)
        self.assertEqual(self.post(client, 'platform-schools', 'switch', {'school_id': self.school}).status_code, 200)
        self.assertEqual(client.get('/api/mobile/v1/modules/accounts').status_code, 200)
        with client.session_transaction() as sess:
            token = sess['_csrf_token']
        self.assertEqual(client.post('/api/mobile/v1/platform', json={}, headers={'X-CSRFToken': token}).status_code, 200)
        self.assertEqual(client.get('/api/mobile/v1/modules/accounts').status_code, 403)


if __name__ == '__main__':
    unittest.main()
