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

    def test_student_cannot_open_attendance_for_unassigned_subject(self):
        with patch.object(
            student_routes, 'get_student_record',
            return_value={'id': 42, 'section_id': 9, 'status': 'Active'}
        ), patch.object(
            student_routes, 'query',
            return_value=[{'id': 6, 'subject_name': 'Maths'}]
        ) as query_mock:
            response = self.client.get('/student/attendance?subject_id=88')

        self.assertEqual(response.status_code, 302)
        self.assertEqual(response.headers['Location'], '/student/attendance')
        query_mock.assert_called_once()

    def test_student_dashboard_skips_removed_summary_queries(self):
        student = {
            'id': 42, 'section_id': 9, 'grade_id': 4,
            'status': 'Active', 'name': 'Student',
        }
        with patch.object(student_routes, 'get_student_record', return_value=student), \
                patch.object(student_routes, 'query', return_value=[]) as query_mock, \
                patch.object(student_routes, 'render_template', return_value='dashboard') as render_mock:
            response = self.client.get('/student/dashboard')

        self.assertEqual(response.status_code, 200)
        self.assertEqual(query_mock.call_count, 2)
        self.assertEqual(render_mock.call_args.args[0], 'student/dashboard.html')
        self.assertNotIn('attendance_stats', render_mock.call_args.kwargs)
        self.assertNotIn('pending_assignments', render_mock.call_args.kwargs)

    def test_student_attendance_history_is_limited_to_current_section(self):
        subject = {'id': 6, 'subject_name': 'Maths'}
        with patch.object(
            student_routes, 'get_student_record',
            return_value={'id': 42, 'section_id': 9, 'grade_id': 4, 'status': 'Active'}
        ), patch.object(
            student_routes, 'query',
            side_effect=[
                [subject],
                {'total': 1, 'present': 1, 'absent': 0, 'late': 0, 'leave_count': 0},
                [],
            ]
        ) as query_mock, patch.object(
            student_routes, 'render_template', return_value='attendance page'
        ) as render_mock:
            response = self.client.get('/student/attendance?subject_id=6')

        self.assertEqual(response.status_code, 200)
        detail_sql, detail_params = query_mock.call_args_list[2].args
        self.assertIn('a.section_id = %s', detail_sql)
        self.assertIn('ORDER BY a.date DESC, a.marked_at DESC', detail_sql)
        self.assertEqual(detail_params, (42, 6, 23, 23, 9))
        self.assertEqual(render_mock.call_args.kwargs['selected_subject_name'], 'Maths')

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

    def test_removed_teacher_class_request_route_is_not_available(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'Teacher'
        response = self.client.post('/teacher/request-class', data={
            'class_name': 'Removed feature',
        })
        self.assertEqual(response.status_code, 404)


if __name__ == '__main__':
    unittest.main()
