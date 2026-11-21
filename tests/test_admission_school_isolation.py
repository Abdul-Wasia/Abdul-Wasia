import os
import unittest
from datetime import datetime, timedelta
from io import BytesIO
from unittest.mock import patch


with patch.dict(os.environ, {'DEBUG': 'true', 'SECRET_KEY': 'admission-isolation-test-secret'}):
    with patch('database.connection.query'):
        import app as schoolsync_app

import routes.admission_routes as admission_routes


class AdmissionSchoolIsolationTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.app_query_patcher = patch.object(schoolsync_app, 'query', return_value=None)
        self.app_query_patcher.start()
        self.addCleanup(self.app_query_patcher.stop)
        self.client = schoolsync_app.app.test_client()
        with self.client.session_transaction() as session:
            session['_csrf_token'] = 'admission-isolation-csrf'

    def _post_form(self, endpoint, data):
        payload = dict(data)
        payload['csrf_token'] = 'admission-isolation-csrf'
        return self.client.post(endpoint, data=payload)

    def _application_data(self, **overrides):
        application = {
            'id': 42,
            'application_ref': 'synthetic-reference',
            'access_token_hash': admission_routes.hashlib.sha256(
                b'synthetic-access-code'
            ).hexdigest(),
            'token_expires_at': datetime.now() + timedelta(minutes=10),
            'status': 'Incomplete',
        }
        application.update(overrides)
        return application

    def test_invalid_school_code_never_falls_back_to_demo(self):
        with self.client.session_transaction() as session:
            session['admission_school_code'] = 'DEMO'
            session['admission_school_id'] = 1
        with patch.object(admission_routes, 'query', return_value=None) as query_mock:
            response = self.client.get('/admission?school_code=NOT_A_SCHOOL')

        self.assertEqual(response.status_code, 404)
        query_mock.assert_called_once()
        self.assertEqual(query_mock.call_args.args[1], ('NOT_A_SCHOOL',))

    def test_public_form_uses_only_selected_school_grades_and_intake(self):
        calls = []

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            calls.append((sql, params))
            if 'FROM admission_intake' in sql:
                return {'school_id': 23, 'is_open': 1}
            if 'FROM schools' in sql:
                return {'id': 23, 'code': 'NORTH'}
            if 'FROM grades' in sql:
                return [{'id': 77, 'name': 'Grade 7'}]
            self.fail(f'Unexpected query: {sql}')

        with patch.object(admission_routes, 'query', side_effect=fake_query):
            response = self.client.get('/admission?school_code=north')

        self.assertEqual(response.status_code, 200)
        self.assertEqual(calls[1][1], (23,))
        self.assertIn('WHERE school_id = %s', calls[2][0])
        self.assertEqual(calls[2][1], (23,))

    def test_duplicate_check_is_limited_to_selected_school(self):
        calls = []

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            calls.append((sql, params))
            if 'FROM admission_intake' in sql:
                return {'school_id': 23, 'is_open': 1}
            if 'FROM schools' in sql:
                return {'id': 23, 'code': 'NORTH'}
            if 'FROM grades' in sql:
                return {'id': 77}
            if 'FROM admission_applications' in sql:
                return {'id': 91}
            self.fail(f'Unexpected query: {sql}')

        with patch.object(admission_routes, 'query', side_effect=fake_query), patch.object(
            admission_routes, 'transaction_with_insert_id'
        ) as transaction_mock:
            response = self._post_form('/admission', {
                'school_code': 'NORTH',
                'applicant_name': 'Synthetic Applicant',
                'guardian_name': 'Synthetic Guardian',
                'guardian_phone': '555-0100',
                'contact_phone': '555-0101',
                'address': 'Synthetic address',
                'previous_school': 'Synthetic School',
                'previous_grade': 'Grade 6',
                'applied_grade_id': '77',
                'dob': '2015-02-03',
                'gender': 'Other',
            })

        self.assertEqual(response.status_code, 302)
        duplicate_sql, duplicate_params = calls[-1]
        self.assertIn('school_id = %s', duplicate_sql)
        self.assertEqual(duplicate_params[0], 23)
        transaction_mock.assert_not_called()

    def test_public_application_document_and_audit_writes_keep_school_scope(self):
        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            if 'FROM admission_intake' in sql:
                return {'school_id': 23, 'is_open': 1}
            if 'FROM grades' in sql:
                return {'id': 77}
            if 'FROM admission_applications' in sql:
                return None
            if 'SELECT u.id FROM users u' in sql:
                return []
            if 'FROM schools' in sql:
                return {'id': 23, 'code': 'NORTH'}
            self.fail(f'Unexpected query: {sql}')

        writes = []

        def capture_transaction(statements, require_affected_rows=False):
            writes.extend(statements)
            self.assertTrue(require_affected_rows)
            self.assertEqual(statements[0][1][-1], 23)
            return 82

        with patch.object(admission_routes, 'query', side_effect=fake_query), patch.object(
            admission_routes, 'save_validated_upload', return_value='synthetic-document.pdf'
        ), patch.object(
            admission_routes, 'transaction_with_insert_id', side_effect=capture_transaction
        ):
            response = self.client.post(
                '/admission',
                data={
                    'csrf_token': 'admission-isolation-csrf',
                    'school_code': 'NORTH',
                    'applicant_name': 'Synthetic Applicant',
                    'guardian_name': 'Synthetic Guardian',
                    'guardian_phone': '555-0100',
                    'contact_phone': '555-0101',
                    'address': 'Synthetic address',
                    'previous_school': 'Synthetic School',
                    'previous_grade': 'Grade 6',
                    'applied_grade_id': '77',
                    'dob': '2015-02-03',
                    'gender': 'Other',
                    'document_birth_certificate': (
                        BytesIO(b'%PDF-synthetic'),
                        'birth-certificate.pdf',
                    ),
                },
                content_type='multipart/form-data',
            )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(len(writes), 3)
        self.assertIn('a.school_id = %s', writes[1][0])
        self.assertEqual(writes[1][1](82)[-1], 23)
        self.assertIn('a.school_id = %s', writes[2][0])
        self.assertEqual(writes[2][1](82)[-1], 23)

    def test_status_reference_from_another_school_cannot_authenticate(self):
        calls = []

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            calls.append((sql, params))
            if 'FROM schools' in sql:
                return {'id': 23, 'code': 'NORTH'}
            if 'FROM admission_applications' in sql:
                return None
            self.fail(f'Unexpected query: {sql}')

        with patch.object(admission_routes, 'query', side_effect=fake_query):
            response = self._post_form('/admission/status', {
                'school_code': 'NORTH',
                'application_ref': 'reference-from-south',
                'access_token': 'synthetic-access-code',
            })

        self.assertEqual(response.status_code, 400)
        self.assertIn('school_id = %s', calls[-1][0])
        self.assertEqual(calls[-1][1], ('reference-from-south', 23))
        with self.client.session_transaction() as session:
            self.assertNotIn('admission_application_ref', session)

    def test_authenticated_status_session_is_bound_to_its_school(self):
        with self.client.session_transaction() as session:
            session['admission_school_code'] = 'NORTH'
            session['admission_school_id'] = 23
            session['admission_application_ref'] = 'reference-from-south'
            session['admission_application_school_id'] = 24
        with patch.object(
            admission_routes,
            'query',
            return_value={'id': 23, 'code': 'NORTH'}
        ) as query_mock:
            response = self.client.get('/admission/status/view')

        self.assertEqual(response.status_code, 302)
        self.assertEqual(query_mock.call_count, 1)
        self.assertIn('FROM schools', query_mock.call_args.args[0])

    def test_valid_status_token_is_bound_to_the_selected_school(self):
        calls = []

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            calls.append((sql, params))
            if 'FROM schools' in sql:
                return {'id': 23, 'code': 'NORTH'}
            if 'FROM admission_applications' in sql:
                return self._application_data()
            self.fail(f'Unexpected query: {sql}')

        with patch.object(admission_routes, 'query', side_effect=fake_query):
            response = self._post_form('/admission/status', {
                'school_code': 'NORTH',
                'application_ref': 'synthetic-reference',
                'access_token': 'synthetic-access-code',
            })

        self.assertEqual(response.status_code, 302)
        self.assertEqual(calls[-1][1], ('synthetic-reference', 23))
        with self.client.session_transaction() as session:
            self.assertEqual(session['admission_application_school_id'], 23)

    def test_staff_application_detail_is_scoped_to_session_school(self):
        with self.client.session_transaction() as session:
            session.update({
                'user_id': 8,
                'user_type': 'IT_Admin',
                'school_id': 23,
            })
        calls = []

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            calls.append((sql, params))
            if 'FROM admission_applications' in sql:
                return None
            self.fail(f'Unexpected query: {sql}')

        with patch.object(admission_routes, 'query', side_effect=fake_query):
            response = self.client.get('/admin/enrollment/admissions/501')

        self.assertEqual(response.status_code, 404)
        self.assertIn('a.school_id = %s', calls[-1][0])
        self.assertEqual(calls[-1][1], (501, 23))

    def test_intake_toggle_updates_only_the_logged_in_school(self):
        with self.client.session_transaction() as session:
            session.update({
                'user_id': 8,
                'user_type': 'IT_Admin',
                'school_id': 23,
            })
        with patch.object(
            admission_routes, 'query', return_value={'id': 9}
        ), patch.object(admission_routes, 'transaction', return_value=True) as transaction_mock, patch.object(
            admission_routes, 'log_activity'
        ):
            response = self._post_form('/admin/enrollment/admissions/intake', {'action': 'open'})

        self.assertEqual(response.status_code, 302)
        writes = transaction_mock.call_args.args[0]
        self.assertIn('WHERE school_id = %s', writes[0][0])
        self.assertEqual(writes[0][1][-1], 23)


if __name__ == '__main__':
    unittest.main()
