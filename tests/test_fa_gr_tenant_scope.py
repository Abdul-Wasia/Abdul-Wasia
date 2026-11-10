"""Focused mocked Flask-client tests for FA and GR school scoping."""

import unittest
from unittest.mock import patch

with patch('database.connection.query'):
    import app as schoolsync_app

import routes.fa_routes as fa_routes
import routes.gr_routes as gr_routes


class SchoolIsolationRouteTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.client = schoolsync_app.app.test_client()

    def set_identity(self, role):
        with self.client.session_transaction() as session:
            session['user_id'] = 42
            session['user_type'] = role
            session['school_id'] = 23
            session['_csrf_token'] = 'school-isolation-test-token'

    def post_with_csrf(self, path, data):
        payload = dict(data)
        payload['csrf_token'] = 'school-isolation-test-token'
        return self.client.post(path, data=payload)

    def test_gr_verify_restricts_path_student_id_to_session_school(self):
        self.set_identity('GR_Office')
        with patch.object(gr_routes, 'query', side_effect=[
            {'id': 8},
            None,
        ]) as query_mock:
            response = self.client.get('/gr/verify/901')

        self.assertEqual(response.status_code, 302)
        student_sql, student_params = query_mock.call_args_list[1].args[:2]
        self.assertIn('s.school_id = %s', student_sql)
        self.assertEqual(student_params, (901, 23))

    def test_gr_registration_rejects_foreign_section_before_student_insert(self):
        self.set_identity('GR_Office')
        with patch.object(gr_routes, 'query', side_effect=[
            {'id': 8},
            [],
            None,
        ]) as query_mock:
            response = self.post_with_csrf('/gr/register', {
                'name': 'Student',
                'father_name': 'Parent',
                'section_id': '701',
                'roll_number': '4',
                'dob': '2012-01-01',
                'gender': 'Other',
            })

        self.assertEqual(response.status_code, 302)
        validation_sql, validation_params = query_mock.call_args_list[-1].args[:2]
        self.assertIn('g.school_id = %s', validation_sql)
        self.assertEqual(validation_params, ('701', 23))
        self.assertFalse(any(
            'INSERT INTO students' in call.args[0]
            for call in query_mock.call_args_list
        ))

    def test_fa_fee_structure_rejects_foreign_grade(self):
        self.set_identity('FA')
        with patch.object(fa_routes, 'query', return_value=None) as query_mock:
            response = self.post_with_csrf('/fa/fees/set-structure', {
                'grade_id': '77',
                'amount': '500',
            })

        self.assertEqual(response.status_code, 302)
        sql, params = query_mock.call_args.args[:2]
        self.assertIn('school_id = %s', sql)
        self.assertEqual(params, (77, 23))
        self.assertNotIn('INSERT INTO fee_structure', sql)

    def test_fa_report_is_filtered_by_session_school(self):
        self.set_identity('FA')
        with patch.object(fa_routes, 'query', return_value=[]) as query_mock:
            response = self.client.get('/fa/reports')

        self.assertEqual(response.status_code, 200)
        sql, params = query_mock.call_args.args[:2]
        self.assertIn('g.school_id = %s', sql)
        self.assertEqual(params, (23,))


if __name__ == '__main__':
    unittest.main()
