import os
import unittest
from unittest.mock import patch

with patch.dict(os.environ, {'DEBUG': 'true', 'SECRET_KEY': 'tenant-route-test-secret'}):
    with patch('database.connection.query'):
        import app as schoolsync_app

import routes.admin_routes as admin_routes
import routes.calendar_routes as calendar_routes
import routes.library_routes as library_routes
import routes.notice_routes as notice_routes


class TenantRouteHardeningTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.client = schoolsync_app.app.test_client()
        with self.client.session_transaction() as session:
            session['user_id'] = 52
            session['username'] = 'tenant-admin'
            session['user_type'] = 'IT_Admin'
            session['school_id'] = 17
            session['school_code'] = 'TENANT17'
            session['_csrf_token'] = 'tenant-test-token'

    def test_create_grade_explicitly_uses_current_school(self):
        with patch.object(admin_routes, 'query', return_value=8) as query_mock:
            response = self.client.post(
                '/admin/create-grade',
                data={'name': 'Grade 1', 'csrf_token': 'tenant-test-token'}
            )

        self.assertEqual(response.status_code, 302)
        query_mock.assert_called_once_with(
            'INSERT INTO grades (school_id, name, created_by) VALUES (%s, %s, %s)',
            (17, 'Grade 1', 52)
        )

    def test_toggle_user_does_not_change_user_from_another_school(self):
        with patch.object(admin_routes, 'query', return_value=None) as query_mock:
            response = self.client.post(
                '/admin/toggle-user/101',
                data={'csrf_token': 'tenant-test-token'}
            )

        self.assertEqual(response.status_code, 302)
        query_mock.assert_called_once()
        self.assertIn("u.school_id = %s", query_mock.call_args.args[0])
        self.assertIn("principal_role.user_type = 'Principal'", query_mock.call_args.args[0])
        self.assertIn("u.is_super_admin = 0", query_mock.call_args.args[0])
        self.assertEqual(query_mock.call_args.args[1], (101, 17))
        self.assertTrue(query_mock.call_args.kwargs['fetch_one'])

    def test_notice_delete_requires_current_school_ownership(self):
        with patch.object(notice_routes, 'query', return_value=None) as query_mock:
            response = self.client.post(
                '/notices/delete/101',
                data={'csrf_token': 'tenant-test-token'}
            )

        self.assertEqual(response.status_code, 404)
        query_mock.assert_called_once_with(
            'SELECT id FROM announcements WHERE id = %s AND school_id = %s',
            (101, 17),
            fetch_one=True
        )

    def test_latest_notice_api_is_scoped_to_current_school(self):
        with patch.object(notice_routes, 'query', return_value=[]) as query_mock:
            response = self.client.get('/notices/api/latest')

        self.assertEqual(response.status_code, 200)
        self.assertEqual(query_mock.call_args.args[1], (17, 'IT_Admin'))
        self.assertIn('WHERE school_id = %s', query_mock.call_args.args[0])

    def test_calendar_api_is_scoped_to_current_school(self):
        with patch.object(calendar_routes, 'query', return_value=[]) as query_mock:
            response = self.client.get('/calendar/api/events')

        self.assertEqual(response.status_code, 200)
        self.assertEqual(query_mock.call_args.args[1][0], 17)
        self.assertIn('WHERE school_id = %s', query_mock.call_args.args[0])

    def test_cannot_issue_another_schools_book(self):
        with patch.object(library_routes, 'query', return_value=None) as query_mock:
            response = self.client.post(
                '/library/issue',
                data={
                    'book_id': '202',
                    'recipient_type': 'Student',
                    'student_id': '303',
                    'csrf_token': 'tenant-test-token',
                }
            )

        self.assertEqual(response.status_code, 302)
        self.assertEqual(query_mock.call_count, 1)
        self.assertIn('school_id = %s', query_mock.call_args.args[0])
        self.assertEqual(query_mock.call_args.args[1], (202, 17))

    def test_static_upload_paths_are_not_publicly_served(self):
        client = schoolsync_app.app.test_client()

        material_response = client.get('/static/uploads/materials/example.pdf')
        submission_response = client.get('/static/uploads/submissions/example.pdf')

        self.assertEqual(material_response.status_code, 404)
        self.assertEqual(submission_response.status_code, 403)

if __name__ == '__main__':
    unittest.main()
