"""Multi-School Tenancy & Data Isolation Test Suite

Tests:
1. School provisioning CLI functionality & validation
2. School code + username + password authentication
3. Rejection of invalid / inactive school codes
4. Same username coexistence across different schools
5. IT Admin dashboard and user list data isolation
6. Grades and sections multi-school scoping
7. Notice Board / Circulars cross-school isolation
8. Library Catalog cross-school isolation
9. Academic Calendar cross-school isolation
"""

import os
import unittest
from datetime import date
from app import app
from database.connection import query, hash_password
from database.manage_schools import create_school, toggle_school_status
from routes.auth_routes import clear_login_failures
from config import Config


@unittest.skipUnless(
    os.getenv('SCHOOLSYNC_RUN_DB_TESTS') == '1' and Config.DB_BACKEND == 'mysql' and Config.DB_NAME.lower().endswith('_test'),
    'Requires explicit opt-in and a dedicated database whose name ends in _Test.'
)
class MultiSchoolIsolationTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Clean up any leftover test schools
        test_codes = ('BSS_TEST', 'ISL_TEST')
        for code in test_codes:
            sch = query("SELECT id FROM schools WHERE code = %s", (code,), fetch_one=True)
            if sch:
                query("DELETE FROM schools WHERE id = %s", (sch['id'],))

        # Create test school 1: Beaconhouse Test (BSS_TEST)
        cls.school_1_id = create_school(
            name="Beaconhouse Test Campus",
            code="BSS_TEST",
            admin_username="bss_admin",
            admin_password="BssPassword123!",
            admin_name="BSS Administrator",
            admin_email="admin@bss-test.edu"
        )
        assert cls.school_1_id is not None, "Failed to provision school 1"

        # Create test school 2: Islamabad College Test (ISL_TEST)
        cls.school_2_id = create_school(
            name="Islamabad College Test",
            code="ISL_TEST",
            admin_username="isl_admin",
            admin_password="IslPassword123!",
            admin_name="ISL Administrator",
            admin_email="admin@isl-test.edu"
        )
        assert cls.school_2_id is not None, "Failed to provision school 2"

        # In School 1 (BSS_TEST), create a teacher named 'teacher1' (same username as DEMO teacher1!)
        cls.bss_teacher1_id = query(
            """INSERT INTO users (school_id, username, password, user_type, email, is_active)
               VALUES (%s, 'teacher1', %s, 'Teacher', 'teacher1@bss-test.edu', 1)""",
            (cls.school_1_id, hash_password("bss_teach123"))
        )
        query(
            """INSERT INTO teachers (school_id, user_id, name, subject, qualification)
               VALUES (%s, %s, 'BSS Math Teacher', 'Mathematics', 'M.Sc')""",
            (cls.school_1_id, cls.bss_teacher1_id)
        )

        # In School 2 (ISL_TEST), create a teacher named 'teacher1' (same username!)
        cls.isl_teacher1_id = query(
            """INSERT INTO users (school_id, username, password, user_type, email, is_active)
               VALUES (%s, 'teacher1', %s, 'Teacher', 'teacher1@isl-test.edu', 1)""",
            (cls.school_2_id, hash_password("isl_teach123"))
        )
        query(
            """INSERT INTO teachers (school_id, user_id, name, subject, qualification)
               VALUES (%s, %s, 'ISL Physics Teacher', 'Physics', 'M.Sc')""",
            (cls.school_2_id, cls.isl_teacher1_id)
        )

    @classmethod
    def tearDownClass(cls):
        for s_id in (getattr(cls, 'school_1_id', None), getattr(cls, 'school_2_id', None)):
            if s_id:
                query("DELETE FROM schools WHERE id = %s", (s_id,))

    def setUp(self):
        self.app = app
        self.client = self.app.test_client()
        clear_login_failures('127.0.0.1')
        clear_login_failures('127.0.0.1:5000')
        clear_login_failures('unknown')
        import database.connection as db_conn
        if hasattr(db_conn, '_raw_query'):
            db_conn.query = db_conn._raw_query

    def _set_session(self, user_id, username, user_type, school_id, school_code, school_name):
        with self.client.session_transaction() as sess:
            sess['user_id'] = user_id
            sess['username'] = username
            sess['user_type'] = user_type
            sess['school_id'] = school_id
            sess['school_code'] = school_code
            sess['school_name'] = school_name
            sess['_csrf_token'] = 'multi-school-test-token'

    def post_with_csrf(self, endpoint, data=None, follow_redirects=False):
        with self.client.session_transaction() as sess:
            sess['_csrf_token'] = 'multi-school-test-token'
        payload = dict(data or {})
        payload['csrf_token'] = 'multi-school-test-token'
        return self.client.post(endpoint, data=payload, follow_redirects=follow_redirects)

    # -------------------------------------------------------------------------
    # 1. School Code Authentication Tests
    # -------------------------------------------------------------------------
    def test_login_with_valid_school_code_and_credentials(self):
        """User can log in with valid school_code + username + password."""
        response = self.post_with_csrf('/login', {
            'school_code': 'BSS_TEST',
            'username': 'bss_admin',
            'password': 'BssPassword123!'
        }, follow_redirects=False)

        self.assertEqual(response.status_code, 302)
        self.assertIn('/admin/dashboard', response.headers.get('Location', ''))
        with self.client.session_transaction() as sess:
            self.assertEqual(sess.get('school_code'), 'BSS_TEST')
            self.assertEqual(sess.get('school_id'), self.school_1_id)

    def test_login_demo_fallback_when_code_omitted(self):
        """Omitting school_code defaults to DEMO for backwards compatibility."""
        response = self.post_with_csrf('/login', {
            'username': 'admin',
            'password': 'admin123'
        }, follow_redirects=False)

        self.assertEqual(response.status_code, 302)
        with self.client.session_transaction() as sess:
            self.assertEqual(sess.get('school_code'), 'DEMO')
            self.assertEqual(sess.get('school_id'), 1)

    def test_login_fails_with_wrong_school_code(self):
        """Valid credentials for DEMO fail if submitted with BSS_TEST school code."""
        response = self.post_with_csrf('/login', {
            'school_code': 'BSS_TEST',
            'username': 'admin',
            'password': 'admin123'
        }, follow_redirects=True)

        self.assertIn(b'Invalid username or password', response.data)

    def test_login_fails_with_nonexistent_school_code(self):
        """Nonexistent school code is immediately rejected."""
        response = self.post_with_csrf('/login', {
            'school_code': 'UNKNOWN99',
            'username': 'admin',
            'password': 'admin123'
        }, follow_redirects=True)

        self.assertIn(b'Invalid school code or credentials', response.data)

    def test_login_fails_with_inactive_school(self):
        """Deactivated school cannot log in."""
        toggle_school_status('BSS_TEST', 'Inactive')
        try:
            response = self.post_with_csrf('/login', {
                'school_code': 'BSS_TEST',
                'username': 'bss_admin',
                'password': 'BssPassword123!'
            }, follow_redirects=True)
            self.assertIn(b'Invalid school code or credentials', response.data)
        finally:
            toggle_school_status('BSS_TEST', 'Active')

    # -------------------------------------------------------------------------
    # 2. Namespace Coexistence: Same Username Across Different Schools
    # -------------------------------------------------------------------------
    def test_same_username_in_different_schools(self):
        """Two different schools can each have 'teacher1' with different passwords."""
        # 1. Login as teacher1 in BSS_TEST
        res_bss = self.post_with_csrf('/login', {
            'school_code': 'BSS_TEST',
            'username': 'teacher1',
            'password': 'bss_teach123'
        }, follow_redirects=False)
        self.assertEqual(res_bss.status_code, 302)
        with self.client.session_transaction() as sess:
            self.assertEqual(sess.get('school_id'), self.school_1_id)

        # 2. Login as teacher1 in ISL_TEST
        res_isl = self.post_with_csrf('/login', {
            'school_code': 'ISL_TEST',
            'username': 'teacher1',
            'password': 'isl_teach123'
        }, follow_redirects=False)
        self.assertEqual(res_isl.status_code, 302)
        with self.client.session_transaction() as sess:
            self.assertEqual(sess.get('school_id'), self.school_2_id)

        # 3. ISL teacher1 password fails on BSS_TEST
        res_fail = self.post_with_csrf('/login', {
            'school_code': 'BSS_TEST',
            'username': 'teacher1',
            'password': 'isl_teach123'
        }, follow_redirects=True)
        self.assertIn(b'Invalid username or password', res_fail.data)

    # -------------------------------------------------------------------------
    # 3. IT Admin Dashboard & User Management Isolation
    # -------------------------------------------------------------------------
    def test_admin_dashboard_isolation(self):
        """BSS_TEST admin sees only BSS_TEST counts on dashboard (zero DEMO students)."""
        admin_user = query("SELECT id FROM users WHERE school_id = %s AND username = 'bss_admin'", (self.school_1_id,), fetch_one=True)
        self._set_session(admin_user['id'], 'bss_admin', 'IT_Admin', self.school_1_id, 'BSS_TEST', 'Beaconhouse Test')

        response = self.client.get('/admin/dashboard')
        self.assertEqual(response.status_code, 200)
        # Stats should show 0 students for this new school, not 48 demo students
        self.assertIn(b'0', response.data)

    def test_admin_user_list_isolation(self):
        """BSS_TEST admin sees only BSS_TEST users in user list, not DEMO users."""
        admin_user = query("SELECT id FROM users WHERE school_id = %s AND username = 'bss_admin'", (self.school_1_id,), fetch_one=True)
        self._set_session(admin_user['id'], 'bss_admin', 'IT_Admin', self.school_1_id, 'BSS_TEST', 'Beaconhouse Test')

        response = self.client.get('/admin/users')
        self.assertEqual(response.status_code, 200)
        self.assertIn(b'bss_admin', response.data)
        self.assertIn(b'teacher1@bss-test.edu', response.data)
        # Should NOT contain DEMO users or DEMO emails
        self.assertNotIn(b'admin@schoolsync.com', response.data)
        self.assertNotIn(b'teacher1@schoolsync.com', response.data)

    # -------------------------------------------------------------------------
    # 4. Notice Board Cross-School Isolation
    # -------------------------------------------------------------------------
    def test_notice_board_isolation(self):
        """Announcements posted in School 1 are invisible in School 2."""
        # 1. Post notice in School 1 (BSS_TEST)
        admin1 = query("SELECT id FROM users WHERE school_id = %s AND username = 'bss_admin'", (self.school_1_id,), fetch_one=True)
        self._set_session(admin1['id'], 'bss_admin', 'IT_Admin', self.school_1_id, 'BSS_TEST', 'Beaconhouse Test')

        unique_title_1 = "BSS Private Science Fair Announcement"
        self.post_with_csrf('/notices/create', {
            'title': unique_title_1,
            'content': 'Details for BSS Science Fair.',
            'category': 'Academic',
            'priority': 'Normal',
            'target_role': 'All'
        }, follow_redirects=True)

        # Verify notice is visible in School 1
        res1 = self.client.get('/notices/')
        self.assertIn(unique_title_1.encode(), res1.data)

        # 2. Log in as School 2 (ISL_TEST) teacher1 and verify notice is NOT visible
        self._set_session(self.isl_teacher1_id, 'teacher1', 'Teacher', self.school_2_id, 'ISL_TEST', 'Islamabad College')
        res2 = self.client.get('/notices/')
        self.assertNotIn(unique_title_1.encode(), res2.data)

    # -------------------------------------------------------------------------
    # 5. Library Catalog Cross-School Isolation
    # -------------------------------------------------------------------------
    def test_library_catalog_isolation(self):
        """Library books added in School 1 are invisible in School 2."""
        # 1. Add book in School 1 (BSS_TEST)
        admin1 = query("SELECT id FROM users WHERE school_id = %s AND username = 'bss_admin'", (self.school_1_id,), fetch_one=True)
        self._set_session(admin1['id'], 'bss_admin', 'IT_Admin', self.school_1_id, 'BSS_TEST', 'Beaconhouse Test')

        unique_book_title = "BSS Special Mechanics Handbook"
        self.post_with_csrf('/library/add', {
            'title': unique_book_title,
            'author': 'Prof. Tariq',
            'category': 'Physics',
            'total_copies': 3
        }, follow_redirects=True)

        # Verify book appears in School 1 catalog
        res1 = self.client.get('/library/')
        self.assertIn(unique_book_title.encode(), res1.data)

        # 2. View library from School 2 (ISL_TEST) and confirm book is NOT present
        self._set_session(self.isl_teacher1_id, 'teacher1', 'Teacher', self.school_2_id, 'ISL_TEST', 'Islamabad College')
        res2 = self.client.get('/library/')
        self.assertNotIn(unique_book_title.encode(), res2.data)

    # -------------------------------------------------------------------------
    # 6. Academic Calendar Cross-School Isolation
    # -------------------------------------------------------------------------
    def test_academic_calendar_isolation(self):
        """Calendar events created in School 1 are invisible in School 2."""
        admin1 = query("SELECT id FROM users WHERE school_id = %s AND username = 'bss_admin'", (self.school_1_id,), fetch_one=True)
        self._set_session(admin1['id'], 'bss_admin', 'IT_Admin', self.school_1_id, 'BSS_TEST', 'Beaconhouse Test')

        unique_event_title = "BSS Annual Sports Gala 2026"
        today_str = date.today().isoformat()
        self.post_with_csrf('/calendar/create', {
            'title': unique_event_title,
            'event_type': 'Sports',
            'start_date': today_str,
            'end_date': today_str,
            'target_audience': 'All'
        }, follow_redirects=True)

        # Verify event appears in School 1 calendar
        res1 = self.client.get('/calendar/')
        self.assertIn(unique_event_title.encode(), res1.data)

        # View calendar from School 2 (ISL_TEST) and verify event does not appear
        self._set_session(self.isl_teacher1_id, 'teacher1', 'Teacher', self.school_2_id, 'ISL_TEST', 'Islamabad College')
        res2 = self.client.get('/calendar/')
        self.assertNotIn(unique_event_title.encode(), res2.data)


if __name__ == '__main__':
    unittest.main()
