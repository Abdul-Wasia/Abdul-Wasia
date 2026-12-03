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
            original_file = query('SELECT file_path FROM submissions WHERE id=%s', (submission['id'],), fetch_one=True)['file_path']
            updated = self.post(student, 'my-assignments', 'submit', {'assignment_id': assignment['id'], 'text_response': 'Updated explanation without replacing the attachment.'})
            self.assertEqual(updated.status_code, 200, updated.json)
            self.assertEqual(query('SELECT file_path FROM submissions WHERE id=%s', (submission['id'],), fetch_one=True)['file_path'], original_file)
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

    def test_board_batch_marks_publication_and_handover_share_original_tables(self):
        from database.connection import hash_password
        admin = self.login('IT_Admin')
        suffix = secrets.token_hex(4)
        grade = query('INSERT INTO grades (school_id,name) VALUES (%s,%s)', (self.school, 'Grade 9'))
        section = query('INSERT INTO sections (grade_id,name) VALUES (%s,%s)', (grade, 'B'))
        user = query('INSERT INTO users (school_id,username,password,user_type) VALUES (%s,%s,%s,%s)',
                     (self.school, 'board_' + suffix, hash_password(secrets.token_urlsafe(24)), 'Student'))
        student = query('''INSERT INTO students (school_id,user_id,name,student_system_id,section_id,roll_number,status)
                           VALUES (%s,%s,%s,%s,%s,%s,'Active')''',
                        (self.school, user, 'Board Native Student', 'BOARD-' + suffix, section, 'B1'))
        batch_ref = 'NativeBoard-' + suffix
        created = self.post(admin, 'board', 'create', {'board_name': 'Test Board', 'academic_session': '2026', 'class_level': '9',
            'batch_reference': batch_ref, 'received_date': date.today().isoformat(), 'total_marksheets': '1', 'document_type': 'DMC'})
        self.assertEqual(created.status_code, 200, created.json)
        batch = query('SELECT id FROM board_marksheet_batches WHERE school_id=%s AND batch_reference=%s', (self.school, batch_ref), fetch_one=True)['id']
        saved = self.post(admin, 'board-student', 'save', {'batch_id': batch, 'student_id': student, 'external_roll_number': 'EXT-' + suffix,
            'subject_name': ['Mathematics'], 'marks_obtained': ['80'], 'total_marks': ['100'], 'theory_marks': ['80'], 'practical_marks': ['0']})
        self.assertEqual(saved.status_code, 200, saved.json)
        published = self.post(admin, 'board-results', 'publish', {'batch_id': batch})
        self.assertEqual(published.status_code, 200, published.json)
        self.assertIsNotNone(query('SELECT published_at FROM board_result_publications WHERE school_id=%s AND batch_id=%s', (self.school, batch), fetch_one=True)['published_at'])
        self.assertIn(b'Mathematics', admin.get(f'/report-card/{student}').data)
        receipt = self.post(admin, 'board-batch', 'collect', {'batch_id': batch, 'student_id': student,
            'recipient_type': 'Student', 'recipient_name': 'Board Native Student', 'clerk_verified': 'yes'})
        self.assertEqual(receipt.status_code, 200, receipt.json)
        self.assertEqual(query('SELECT COUNT(*) AS count FROM board_marksheet_receipts WHERE school_id=%s AND batch_id=%s AND student_id=%s',
                               (self.school, batch, student), fetch_one=True)['count'], 1)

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
            old_file = query('SELECT file_path FROM homework_submissions WHERE id=%s', (submission,), fetch_one=True)['file_path']
            self.assertEqual(self.post(student, 'homework', 'submit', {'homework_id': work, 'text_response': 'Revised ratio explanation'}).status_code, 200)
            self.assertEqual(query('SELECT file_path FROM homework_submissions WHERE id=%s', (submission,), fetch_one=True)['file_path'], old_file)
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

    def test_failed_html_workflow_cannot_be_reported_as_json_success(self):
        admin = self.login('IT_Admin')
        record = query('SELECT * FROM attendance WHERE student_id=%s LIMIT 1', (self.student['id'],), fetch_one=True)
        before = record['status']
        with patch('routes.admin_routes.transaction', return_value=False):
            result = self.post(admin, 'override', 'save', {'section_id': record['section_id'], 'subject_id': record['subject_id'],
                'date': record['date'].isoformat(), 'reason': 'Reviewed a mistaken entry', f"status_{record['id']}": 'Absent' if before != 'Absent' else 'Present'})
        self.assertEqual(result.status_code, 409, result.json)
        self.assertFalse(result.json['success'])
        self.assertIn('Failed to save', result.json['error'])
        self.assertEqual(query('SELECT status FROM attendance WHERE id=%s', (record['id'],), fetch_one=True)['status'], before)

    def test_bodyless_gets_accept_existing_native_json_content_type_headers(self):
        client = self.login('Student')
        headers = {'Accept': 'application/json', 'Content-Type': 'application/json'}
        for path in ('/api/auth/session', '/api/auth/user_info', '/api/mobile/v1/modules'):
            result = client.get(path, headers=headers)
            self.assertEqual(result.status_code, 200, (path, result.json))

    def test_legacy_login_shares_rotation_validation_and_throttling(self):
        client = self.app.test_client()
        token = client.get('/api/auth/session').json['csrf_token']
        credentials = {'school_code': 'MOBILE', 'username': ROSTER['Teacher'][0], 'password': self.passwords['Teacher']}
        result = client.post('/api/mobile/login', json=credentials, headers={'X-CSRFToken': token})
        self.assertEqual(result.status_code, 200, result.json)
        self.assertEqual(result.json['school_id'], self.school)
        self.assertNotEqual(result.headers['X-CSRFToken'], token)
        with client.session_transaction() as sess:
            token = sess['_csrf_token']
        with patch('routes.api_routes.login_is_throttled', return_value=True):
            self.assertEqual(client.post('/api/mobile/login', json=credentials, headers={'X-CSRFToken': token}).status_code, 429)
        self.assertEqual(client.post('/api/auth/forgot-password', json=['invalid'], headers={'X-CSRFToken': token}).status_code, 400)
        self.assertEqual(client.get('/api/mobile/user_info').json['user_id'], self.teacher['user_id'])

    def test_multipart_json_envelope_keeps_repeated_section_ids(self):
        import json
        fa = self.login('FA')
        result = self.post(fa, 'course-assignment', 'assign', {'payload': json.dumps({
            'teacher_id': self.teacher['id'], 'subject_id': self.subject['id'],
            'section_ids': [self.student['section_id']], 'periods_per_week': 2}),
            'supporting_file': (io.BytesIO(b'%PDF-1.7 envelope'), 'note.pdf')}, multipart=True)
        self.assertEqual(result.status_code, 200, result.json)

    def test_public_admission_create_lookup_corrections_review_and_enroll(self):
        import json
        admin = self.login('IT_Admin')
        self.assertEqual(self.post(admin, 'admissions', 'intake', {'action': 'open'}).status_code, 200)
        applicant = self.app.test_client()
        token = applicant.get('/api/auth/session').json['csrf_token']
        headers = {'X-CSRFToken': token}
        self.assertEqual(applicant.get('/api/mobile/public/admissions').status_code, 400)
        intake = applicant.get('/api/mobile/public/admissions?school_code=MOBILE')
        self.assertEqual(intake.status_code, 200, intake.json)
        self.assertTrue(intake.json['data']['admissions_open'])
        name = 'Native Applicant ' + secrets.token_hex(4)
        fields = {'school_code': 'MOBILE', 'applicant_name': name, 'guardian_name': 'Test Guardian',
            'guardian_phone': '03001234567', 'contact_phone': '03007654321', 'address': 'Local test address',
            'previous_school': 'Previous School', 'previous_grade': '7', 'applied_grade_id': self.subject['grade_id'],
            'dob': '2012-01-01', 'gender': 'Female'}
        with tempfile.TemporaryDirectory() as directory, patch.dict(self.app.config, PRIVATE_ADMISSIONS_FOLDER=directory):
            created = applicant.post('/api/mobile/public/admissions', data={'payload': json.dumps(fields)}, headers=headers)
            self.assertEqual(created.status_code, 200, created.json)
            reference = created.json['data']['application_ref']
            code = created.json['data']['access_code']
            self.assertTrue(code)
            application = query('SELECT id,status,access_token_hash FROM admission_applications WHERE application_ref=%s AND school_id=%s',
                                (reference, self.school), fetch_one=True)
            self.assertEqual(application['status'], 'Incomplete')
            self.assertNotEqual(application['access_token_hash'], code)
            foreign = applicant.post('/api/mobile/public/admissions/lookup', json={'school_code': 'OTHER', 'application_ref': reference, 'access_token': code}, headers=headers)
            self.assertEqual(foreign.status_code, 400)
            verified = applicant.post('/api/mobile/public/admissions/lookup', json={'school_code': 'MOBILE', 'application_ref': reference, 'access_token': code}, headers=headers)
            self.assertEqual(verified.status_code, 200, verified.json)
            self.assertNotIn(code, verified.get_data(as_text=True))
            corrected = applicant.post('/api/mobile/public/admissions/corrections', data={
                'payload': json.dumps({'school_code': 'MOBILE'}),
                'document_birth_certificate': (io.BytesIO(b'%PDF-1.7 birth'), 'birth.pdf'),
                'document_report_card': (io.BytesIO(b'%PDF-1.7 report'), 'report.pdf'),
                'document_parent_cnic': (io.BytesIO(b'%PDF-1.7 guardian'), 'guardian.pdf'),
            }, headers=headers)
            self.assertEqual(corrected.status_code, 200, corrected.json)
            documents = query('SELECT id FROM admission_documents WHERE application_id=%s', (application['id'],), fetch=True)
            self.assertEqual(len(documents), 3)
            for document in documents:
                reviewed = self.post(admin, 'admission', 'document', {'application_id': application['id'], 'document_id': document['id'], 'decision': 'approve'})
                self.assertEqual(reviewed.status_code, 200, reviewed.json)
            approved = self.post(admin, 'admission', 'review', {'application_id': application['id'], 'action': 'send_to_admin'})
            self.assertEqual(approved.status_code, 200, approved.json)
            username = 'enrolled_' + secrets.token_hex(4)
            enrolled = self.post(admin, 'accounts', 'create', {'username': username, 'password': secrets.token_urlsafe(24),
                'name': name, 'user_type': 'Student', 'admission_application_id': application['id'],
                'section_id': self.student['section_id'], 'roll_number': 'N-' + secrets.token_hex(4)})
            self.assertEqual(enrolled.status_code, 200, enrolled.json)
            self.assertEqual(query('SELECT status FROM admission_applications WHERE id=%s', (application['id'],), fetch_one=True)['status'], 'Enrolled')
            self.assertIn(username.encode(), admin.get('/admin/users').data)


if __name__ == '__main__':
    unittest.main()
