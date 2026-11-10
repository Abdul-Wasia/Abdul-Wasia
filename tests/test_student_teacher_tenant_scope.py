import unittest
from unittest.mock import patch

from flask import Blueprint, Flask

import routes.student_routes as student_routes
import routes.teacher_routes as teacher_routes


class StudentTeacherTenantScopeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        app = Flask(__name__)
        app.secret_key = 'student-teacher-tenant-test-key'
        auth_bp = Blueprint('auth', __name__, url_prefix='/auth')
        auth_bp.add_url_rule('/login', 'login', lambda: 'login')
        auth_bp.add_url_rule('/logout', 'logout', lambda: 'logout')
        app.register_blueprint(auth_bp)
        app.register_blueprint(student_routes.student_bp)
        app.register_blueprint(teacher_routes.teacher_bp)
        app.config['TESTING'] = True
        cls.app = app

    def setUp(self):
        self.client = self.app.test_client()
        with self.client.session_transaction() as session:
            session['user_id'] = 101
            session['user_type'] = 'Student'
            session['school_id'] = 23

    def test_assignment_submission_rejects_foreign_section_assignment(self):
        with patch.object(student_routes, 'get_student_record',
                          return_value={'id': 42, 'section_id': 9, 'status': 'Active'}), \
                patch.object(student_routes, 'query', return_value=None) as query_mock, \
                patch.object(student_routes, 'log_activity') as log_activity:
            response = self.client.post('/student/submit/700', data={'text_response': 'answer'})

        self.assertEqual(response.status_code, 302)
        self.assertEqual(query_mock.call_count, 1)
        self.assertIn('g.school_id = %s', query_mock.call_args.args[0])
        self.assertIn(23, query_mock.call_args.args[1])
        log_activity.assert_not_called()

    def test_submission_download_requires_current_school_student(self):
        with patch.object(student_routes, 'query', side_effect=[{'id': 42}, None]) as query_mock:
            response = self.client.get('/student/submission-file/700')

        self.assertEqual(response.status_code, 404)
        for call in query_mock.call_args_list:
            self.assertIn('school_id = %s', call.args[0])
            self.assertIn(23, call.args[1])

    def test_teacher_cannot_mark_attendance_for_unowned_course(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'Teacher'
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 31}), \
                patch.object(teacher_routes, 'query', return_value=None) as query_mock:
            response = self.client.post(
                '/teacher/course/77/88/save-attendance',
                data={'date': '2026-11-09', 'student_ids': ['42'], 'status_42': 'Present'},
            )

        self.assertEqual(response.status_code, 403)
        sql, params = query_mock.call_args.args
        self.assertIn('t.school_id = %s', sql)
        self.assertIn('g.school_id = %s', sql)
        self.assertEqual(params[-3:], (23, 23, 23))

    def test_teacher_material_download_rejects_other_school_material(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'Teacher'
        with patch.object(teacher_routes, 'query', return_value=None) as query_mock:
            response = self.client.get('/teacher/material-file/700')

        self.assertEqual(response.status_code, 404)
        sql, params = query_mock.call_args.args
        self.assertIn('owner_t.school_id = %s', sql)
        self.assertIn('g.school_id = %s', sql)
        self.assertEqual(params[-3:], (23, 23, 23))

    def test_teacher_class_request_rejects_foreign_related_ids(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'Teacher'
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 31}), \
                patch.object(teacher_routes, 'query', return_value=None) as query_mock:
            response = self.client.post('/teacher/request-class', data={
                'class_name': 'Requested class',
                'grade_id': '5',
                'section_id': '51',
                'subject_id': '501',
            })

        self.assertEqual(response.status_code, 302)
        self.assertEqual(query_mock.call_count, 1)
        sql, params = query_mock.call_args.args
        self.assertIn('g.school_id = %s', sql)
        self.assertIn('t.school_id = %s', sql)
        self.assertEqual(params[-3:], (23, 23, 23))


if __name__ == '__main__':
    unittest.main()
