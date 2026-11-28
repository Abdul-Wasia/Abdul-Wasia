import os
import unittest
from datetime import date, timedelta
from unittest.mock import patch

with patch.dict(os.environ, {'DEBUG': 'true', 'SECRET_KEY': 'auth-tenant-recovery-test-secret'}):
    with patch('database.connection.query'):
        import app as schoolsync_app

import routes.auth_routes as auth_routes
import routes.admin_routes as admin_routes


class AuthTenantRecoveryTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.client = schoolsync_app.app.test_client()
        with self.client.session_transaction() as session:
            session['_csrf_token'] = 'auth-recovery-test-token'

    def test_password_recovery_looks_up_user_and_otp_in_selected_school(self):
        with patch.object(auth_routes, 'query', side_effect=[
            {'id': 9},
            {'id': 42, 'username': 'teacher'},
            None,
            None,
            {'name': 'Selected School'},
        ]) as query_mock, patch.object(
            auth_routes, 'generate_otp', return_value='123456'
        ), patch.object(
            auth_routes, 'send_otp_email', return_value=False
        ) as send_email_mock:
            response = self.client.post(
                '/forgot-password',
                data={
                    'school_code': 'SCHOOL09',
                    'email': 'teacher@example.invalid',
                    'csrf_token': 'auth-recovery-test-token',
                }
            )

        self.assertEqual(response.status_code, 302)
        with self.client.session_transaction() as session:
            self.assertEqual(session['reset_school_id'], 9)
            self.assertEqual(session['reset_email'], 'teacher@example.invalid')
        self.assertIn('school_id = %s', query_mock.call_args_list[1].args[0])
        self.assertEqual(query_mock.call_args_list[1].args[1], (9, 'teacher@example.invalid'))
        self.assertIn('INSERT INTO otp_codes (school_id, email, code, expires_at)', query_mock.call_args_list[3].args[0])
        self.assertEqual(query_mock.call_args_list[3].args[1][0:2], (9, 'teacher@example.invalid'))
        send_email_mock.assert_called_once_with(
            'teacher@example.invalid', '123456', 'Selected School'
        )

    def test_password_reset_updates_only_the_selected_school_account(self):
        with self.client.session_transaction() as session:
            session['otp_verified'] = True
            session['reset_email'] = 'teacher@example.invalid'
            session['reset_school_id'] = 9

        with patch.object(auth_routes, 'query') as query_mock, patch.object(
            auth_routes, 'hash_password', return_value='synthetic-hash'
        ):
            response = self.client.post(
                '/reset-password',
                data={
                    'password': 'new-password',
                    'confirm_password': 'new-password',
                    'csrf_token': 'auth-recovery-test-token',
                }
            )

        self.assertEqual(response.status_code, 302)
        query_mock.assert_called_once_with(
            'UPDATE users SET password = %s WHERE email = %s AND school_id = %s',
            ('synthetic-hash', 'teacher@example.invalid', 9)
        )

    def test_expired_school_login_is_denied(self):
        expired_school = {
            'id': 9,
            'code': 'SCHOOL09',
            'name': 'Expired School',
            'status': 'Active',
            'subscription_expires_on': date.today() - timedelta(days=1),
        }
        user = {
            'id': 42,
            'username': 'schooladmin',
            'user_type': 'IT_Admin',
            'password': 'synthetic-hash',
        }
        with patch.object(auth_routes, 'query', side_effect=[
            None,
            expired_school,
            user,
        ]), patch.object(auth_routes, 'check_password', return_value=True):
            response = self.client.post('/login', data={
                'school_code': 'SCHOOL09',
                'username': 'schooladmin',
                'password': 'synthetic-password',
                'csrf_token': 'auth-recovery-test-token',
            })

        self.assertEqual(response.status_code, 403)
        with self.client.session_transaction() as session:
            self.assertNotIn('user_id', session)
        self.assertIn(b'account has expired', response.data)

    def test_expired_school_session_is_logged_out(self):
        with self.client.session_transaction() as session:
            session.update({'user_id': 42, 'user_type': 'Teacher', 'school_id': 9})
        with patch.object(
            schoolsync_app, 'query',
            return_value={'subscription_expires_on': date.today() - timedelta(days=1)}
        ):
            response = self.client.get('/teacher/dashboard')

        self.assertEqual(response.status_code, 302)
        self.assertIn('/login', response.headers['Location'])
        with self.client.session_transaction() as session:
            self.assertNotIn('user_id', session)

    def test_platform_admin_can_extend_expired_school_access(self):
        with self.client.session_transaction() as session:
            session.update({
                'user_id': 1,
                'user_type': 'IT_Admin',
                'is_super_admin': True,
                'platform_mode': True,
            })
        with patch.object(admin_routes, 'query', side_effect=[
            {
                'id': 9,
                'name': 'Expired School',
                'code': 'SCHOOL09',
                'subscription_expires_on': date.today() - timedelta(days=3),
            },
            1,
        ]) as query_mock, patch.object(admin_routes, 'log_activity'):
            response = self.client.post(
                '/admin/schools/9/extend-access',
                data={'extension_days': '10', 'csrf_token': 'auth-recovery-test-token'},
            )

        self.assertEqual(response.status_code, 302)
        self.assertEqual(
            query_mock.call_args_list[1].args,
            (
                'UPDATE schools SET subscription_expires_on = %s WHERE id = %s',
                (date.today() + timedelta(days=10), 9),
            )
        )


if __name__ == '__main__':
    unittest.main()
