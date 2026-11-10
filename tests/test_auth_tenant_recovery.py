import os
import unittest
from unittest.mock import patch

with patch.dict(os.environ, {'DEBUG': 'true', 'SECRET_KEY': 'auth-tenant-recovery-test-secret'}):
    with patch('database.connection.query'):
        import app as schoolsync_app

import routes.auth_routes as auth_routes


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
        ]) as query_mock, patch.object(auth_routes, 'generate_otp', return_value='123456'):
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


if __name__ == '__main__':
    unittest.main()
