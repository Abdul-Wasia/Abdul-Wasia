import os
import unittest
from unittest.mock import patch

with patch.dict(os.environ, {'DEBUG': 'true', 'SECRET_KEY': 'test-secret-key-for-multi-role'}):
    with patch('database.connection.query'):
        import app as schoolsync_app

import routes.admin_routes as admin_routes
import routes.auth_routes as auth_routes
from routes.role_access import ROLE_CHOICES, ROLE_DASHBOARDS, ROLE_ORDER, get_user_roles


class MultiRoleAccessTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.client = schoolsync_app.app.test_client()
        with self.client.session_transaction() as session:
            session['user_id'] = 7
            session['username'] = 'teacher'
            session['user_type'] = 'Teacher'
            session['school_id'] = 3
            session['_csrf_token'] = 'multi-role-test-token'

    def post_with_csrf(self, endpoint, data):
        return self.client.post(
            endpoint,
            data={**data, 'csrf_token': 'multi-role-test-token'}
        )

    def test_role_lookup_repairs_legacy_primary_role_assignment(self):
        role_query = unittest.mock.Mock(side_effect=[
            [],
            1,
            [{'user_type': 'Teacher'}],
        ])

        roles = get_user_roles(7, 3, default_role='Teacher', query_fn=role_query)

        self.assertEqual(roles, ['Teacher'])
        self.assertIn('INSERT IGNORE INTO user_roles', role_query.call_args_list[1].args[0])

    def test_gr_is_not_an_active_or_assignable_role(self):
        role_query = unittest.mock.Mock(return_value=[])

        self.assertNotIn('GR_Office', ROLE_ORDER)
        self.assertNotIn('GR_Office', ROLE_DASHBOARDS)
        self.assertNotIn('GR_Office', [choice['value'] for choice in ROLE_CHOICES])
        self.assertEqual(
            get_user_roles(7, 3, default_role='GR_Office', query_fn=role_query),
            [],
        )
        role_query.assert_called_once()

    def test_login_loads_multiple_roles_for_one_account(self):
        school = {'id': 3, 'code': 'SCHOOL3', 'name': 'Example School'}
        user = {
            'id': 7,
            'school_id': 3,
            'username': 'teacher',
            'password': '$2b$existing',
            'user_type': 'Teacher',
            'email': 'teacher@example.test',
            'is_active': 1,
            'is_super_admin': 0,
        }
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(auth_routes, 'query', side_effect=[
                    None,
                    school,
                    user,
                    [{'user_type': 'Teacher'}, {'user_type': 'FA'}],
                    {'last_login': None},
                    1,
                ]), \
                patch.object(auth_routes, 'check_password', return_value=True), \
                patch.object(auth_routes, 'log_activity'):
            response = self.post_with_csrf('/login', {
                'school_code': 'SCHOOL3',
                'username': 'teacher',
                'password': 'shared-password',
            })

        self.assertEqual(response.status_code, 302)
        self.assertTrue(response.headers['Location'].endswith('/teacher/dashboard'))
        with self.client.session_transaction() as session:
            self.assertEqual(session['available_roles'], ['Teacher', 'FA'])
            self.assertEqual(session['user_type'], 'Teacher')

    def test_switch_role_accepts_only_an_assigned_role(self):
        roles = [{'user_type': 'Teacher'}, {'user_type': 'FA'}]
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(auth_routes, 'query', return_value=roles), \
                patch.object(auth_routes, 'log_activity') as log_activity:
            response = self.post_with_csrf('/switch-role', {'role': 'FA'})

        self.assertEqual(response.status_code, 302)
        self.assertTrue(response.headers['Location'].endswith('/fa/dashboard'))
        with self.client.session_transaction() as session:
            self.assertEqual(session['user_type'], 'FA')
        log_activity.assert_called_once()

    def test_switch_role_rejects_unassigned_role(self):
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(auth_routes, 'query', return_value=[{'user_type': 'Teacher'}]):
            response = self.post_with_csrf('/switch-role', {'role': 'IT_Admin'})

        self.assertEqual(response.status_code, 302)
        with self.client.session_transaction() as session:
            self.assertEqual(session['user_type'], 'Teacher')

    def test_school_admin_can_assign_an_additional_role_to_a_user(self):
        self_user = {
            'id': 12,
            'school_id': 3,
            'user_type': 'Teacher',
            'username': 'teacher2',
            'phone': '555-0100',
            'email': 'teacher@example.test',
            'full_name': 'Teacher Two',
            'has_student_profile': 0,
        }
        statements = []
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', side_effect=[
                    self_user,
                    [{'user_type': 'Teacher'}],
                ]) as admin_query, \
                patch.object(admin_routes, 'transaction', side_effect=lambda writes: statements.extend(writes) or True), \
                patch.object(admin_routes, 'log_activity') as log_activity:
            response = self.post_with_csrf(
                '/admin/users/12/roles',
                {'roles': ['Teacher', 'FA']}
            )

        self.assertEqual(response.status_code, 302)
        self.assertIn('u.is_super_admin = 0', admin_query.call_args_list[0].args[0])
        self.assertTrue(any(
            'INSERT IGNORE INTO user_roles' in sql and params[2] == 'FA'
            for sql, params in statements
        ))
        log_activity.assert_called_once()

    def test_school_admin_can_edit_account_details_without_changing_user_id(self):
        user = {
            'id': 12,
            'username': 'principal-old',
            'email': 'old@example.test',
            'phone': '555-0100',
            'full_name': 'Principal Old',
        }
        statements = []
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', side_effect=[user, None]), \
                patch.object(admin_routes, 'transaction', side_effect=lambda writes: statements.extend(writes) or True), \
                patch.object(admin_routes, 'log_activity') as log_activity:
            response = self.post_with_csrf('/admin/users/12/edit', {
                'name': 'Principal New',
                'username': 'principal-new',
                'email': 'new@example.test',
                'phone': '555-0199',
            })

        self.assertEqual(response.status_code, 302)
        user_update = statements[0]
        self.assertIn('UPDATE users SET username', user_update[0])
        self.assertNotIn('SET id', user_update[0])
        self.assertEqual(user_update[1], ('principal-new', 'new@example.test', '555-0199', 12, 3))
        principal_update = next(write for write in statements if 'UPDATE principals' in write[0])
        self.assertEqual(principal_update[1], ('Principal New', '555-0199', 12))
        log_activity.assert_called_once()

    def test_school_admin_cannot_edit_platform_admin_account(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', return_value=None) as admin_query, \
                patch.object(admin_routes, 'transaction') as transaction:
            response = self.post_with_csrf('/admin/users/1/edit', {
                'name': 'Changed Name',
                'username': 'platform-admin',
                'email': 'new@example.test',
                'phone': '555-0199',
            })

        self.assertEqual(response.status_code, 302)
        self.assertIn('u.is_super_admin = 0', admin_query.call_args.args[0])
        transaction.assert_not_called()

    def test_school_admin_cannot_deactivate_principal_account(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', return_value={
                    'is_active': 1,
                    'is_principal_account': 1,
                }) as query_mock, \
                patch.object(admin_routes, 'log_activity') as log_activity:
            response = self.post_with_csrf('/admin/toggle-user/12', {})

        self.assertEqual(response.status_code, 302)
        query_mock.assert_called_once()
        log_activity.assert_not_called()

    def test_school_admin_can_block_and_unblock_a_school_user(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', side_effect=[
                    {'is_active': 1, 'is_principal_account': 0},
                    1,
                ]) as admin_query, \
                patch.object(admin_routes, 'log_activity') as log_activity:
            response = self.post_with_csrf('/admin/toggle-user/12', {})

        self.assertEqual(response.status_code, 302)
        self.assertIn('UPDATE users SET is_active', admin_query.call_args_list[1].args[0])
        self.assertEqual(admin_query.call_args_list[1].args[1], (0, 12, 3))
        log_activity.assert_called_once()

    def test_school_admin_can_reset_a_school_users_password(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
        user = {'id': 12, 'username': 'teacher2'}
        management_context = {
            'users': [],
            'role_choices': [],
            'sections': [],
            'approved_admissions': [],
            'teacher_subjects': [],
            'user_filters': {'q': '', 'role': '', 'subject': '', 'section_id': None},
        }
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', side_effect=[user, 1]) as admin_query, \
                patch.object(admin_routes, 'hash_password', return_value='hashed-password'), \
                patch.object(admin_routes, 'get_user_management_context', return_value=management_context), \
                patch.object(admin_routes, 'log_activity'):
            response = self.post_with_csrf('/admin/reset-password/12', {
                'new_password': 'temporary123',
                'confirm_password': 'temporary123',
            })

        self.assertEqual(response.status_code, 200)
        self.assertIn('UPDATE users SET password', admin_query.call_args_list[1].args[0])
        self.assertEqual(
            admin_query.call_args_list[1].args[1],
            ('hashed-password', 12, 3)
        )
        self.assertIn(b'temporary123', response.data)

    def test_user_management_shows_clear_block_and_password_controls(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
        user = {
            'id': 12,
            'username': 'teacher2',
            'full_name': 'Teacher Two',
            'user_type': 'Teacher',
            'role_info': 'Mathematics',
            'student_status': None,
            'student_system_id': None,
            'roll_number': None,
            'email': 'teacher@example.test',
            'is_principal_account': 0,
            'is_active': 1,
            'last_login': None,
            'assigned_roles': ['Teacher'],
        }
        management_context = {
            'users': [user],
            'role_choices': [],
            'sections': [],
            'approved_admissions': [],
            'teacher_subjects': [],
            'user_filters': {'q': '', 'role': '', 'subject': '', 'section_id': None},
        }
        with patch.object(schoolsync_app, 'query', return_value=None), patch.object(
            admin_routes, 'get_user_management_context', return_value=management_context
        ):
            response = self.client.get('/admin/users')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Block', response.data)
        self.assertIn(b'Reset password', response.data)
        self.assertRegex(
            response.data,
            rb'<form method="POST" id="resetPasswordForm">\s*'
            rb'<input type="hidden" name="csrf_token"'
        )

    def test_user_management_displays_checkboxes_for_each_assigned_role(self):
        user = {
            'id': 12,
            'username': 'teacher2',
            'full_name': 'Teacher Two',
            'user_type': 'Teacher',
            'role_info': 'Mathematics',
            'student_status': None,
            'student_system_id': None,
            'roll_number': None,
            'email': 'teacher@example.test',
            'is_principal_account': 1,
            'is_active': 1,
            'last_login': None,
        }
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
            session['available_roles'] = ['IT_Admin', 'FA']
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', side_effect=[
                    [user],
                    [{'user_id': 12, 'user_type': 'Teacher'}, {'user_id': 12, 'user_type': 'FA'}],
                    [],
                    [],
                    [],
                ]) as admin_query:
            response = self.client.get('/admin/users')

        self.assertEqual(response.status_code, 200)
        self.assertIn('u.is_super_admin = 0', admin_query.call_args_list[0].args[0])
        self.assertIn(b'Save Roles', response.data)
        self.assertIn(b'value="Teacher"', response.data)
        self.assertIn(b'value="FA"', response.data)
        self.assertIn(b'Switch role', response.data)
        self.assertIn(b'class="btn btn-sm btn-outline-primary admin-user-edit-button"', response.data)
        self.assertIn(b'data-user-id="12"', response.data)
        self.assertIn(b'Protected', response.data)
        self.assertNotIn(b'/admin/toggle-user/12', response.data)

    def test_student_role_cannot_be_granted_without_a_student_profile(self):
        user = {
            'id': 12,
            'school_id': 3,
            'user_type': 'Teacher',
            'username': 'teacher2',
            'phone': '555-0100',
            'email': 'teacher@example.test',
            'full_name': 'Teacher Two',
            'has_student_profile': 0,
        }
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', return_value=user), \
                patch.object(admin_routes, 'transaction') as transaction:
            response = self.post_with_csrf(
                '/admin/users/12/roles',
                {'roles': ['Teacher', 'Student']}
            )

        self.assertEqual(response.status_code, 302)
        transaction.assert_not_called()

    def test_platform_student_metric_leads_to_school_student_report_selection(self):
        school = {
            'id': 5,
            'name': 'Example School',
            'code': 'EXAMPLE',
            'status': 'Active',
            'student_count': 21,
            'teacher_count': 4,
            'section_count': 3,
            'pending_admissions': 0,
            'attendance_rate': None,
            'result_average': None,
        }
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
            session['is_super_admin'] = True
            session['platform_mode'] = True
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', return_value=[school]):
            response = self.client.get('/admin/platform/reports?metric=students')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Select a school below to open its student report.', response.data)
        self.assertIn(b'/admin/schools/5/reports?tab=students', response.data)
        self.assertNotIn(b'Platform Activity', response.data)

    def test_platform_schools_page_renders_selectable_school_cards(self):
        school = {
            'id': 5,
            'name': 'Example School',
            'code': 'EXAMPLE',
            'address': 'Main Street',
            'status': 'Active',
            'user_count': 12,
            'student_count': 8,
            'teacher_count': 3,
            'admin_username': 'school-admin',
            'subscription_expires_on': None,
            'created_at': None,
        }
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
            session['is_super_admin'] = True
        with patch.object(schoolsync_app, 'query', return_value=None), \
                patch.object(admin_routes, 'query', return_value=[school]):
            response = self.client.get('/admin/schools')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'class="platform-school-grid"', response.data)
        self.assertIn(b'Example School', response.data)
        self.assertIn(b'Login ID: EXAMPLE', response.data)
        self.assertIn(b'/admin/schools/5', response.data)
        self.assertNotIn(b'id="schoolsTable"', response.data)

    def test_school_admin_cannot_access_platform_activity(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'
            session['is_super_admin'] = False
            session['platform_mode'] = False
        with patch.object(schoolsync_app, 'query', return_value=None):
            response = self.client.get('/admin/platform/activity')

        self.assertEqual(response.status_code, 302)
        self.assertTrue(response.headers['Location'].endswith('/admin/dashboard'))

    def test_revoked_active_role_is_replaced_before_protected_page_loads(self):
        schoolsync_app.app.config['TESTING'] = False
        try:
            with patch.object(schoolsync_app, 'query', return_value=None), \
                    patch.object(auth_routes, 'query', return_value=[{'user_type': 'FA'}]):
                response = self.client.get('/teacher/dashboard')

            self.assertEqual(response.status_code, 302)
            self.assertTrue(response.headers['Location'].endswith('/'))
            with self.client.session_transaction() as session:
                self.assertEqual(session['user_type'], 'FA')
        finally:
            schoolsync_app.app.config['TESTING'] = True


if __name__ == '__main__':
    unittest.main()
