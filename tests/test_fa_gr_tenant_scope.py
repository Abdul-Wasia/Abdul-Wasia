"""Focused mocked Flask-client tests for FA and Admin Enrollment school scoping."""

import unittest
from datetime import date, time
from unittest.mock import patch

with patch('database.connection.query'):
    import app as schoolsync_app

import routes.fa_routes as fa_routes
import routes.finance_routes as finance_routes
import routes.gr_routes as gr_routes
import routes.document_routes as document_routes


class SchoolIsolationRouteTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.app_query_patcher = patch.object(schoolsync_app, 'query', return_value=None)
        self.app_query_patcher.start()
        self.addCleanup(self.app_query_patcher.stop)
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

    def test_fa_dashboard_shows_first_period_student_attendance_by_class(self):
        self.set_identity('FA')
        first_period_course = {
            'teacher_id': 61,
            'teacher_name': 'First Period Teacher',
            'section_id': 17,
            'grade_name': 'Grade 7',
            'section_name': 'A',
            'subject_name': 'Science',
            'start_time': time(8, 0),
            'end_time': time(8, 45),
            'student_count': 2,
            'marked_count': 2,
        }
        with patch.object(fa_routes, 'query', side_effect=[
            {'id': 5},
            {'count': 3},
            {'count': 20},
            {'count': 2},
            [],
            [first_period_course],
        ]) as query_mock:
            response = self.client.get('/fa/dashboard')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'First-Period Student Attendance', response.data)
        self.assertIn(b'First Period Teacher', response.data)
        self.assertIn(b'2 / 2', response.data)
        self.assertIn(b'Submitted', response.data)
        quick_actions_index = response.data.find(b'Quick Actions')
        stats_index = response.data.find(b'class="stats-grid"', response.data.find(b'Quick Actions') - 200)
        self.assertGreaterEqual(quick_actions_index, 0)
        self.assertGreaterEqual(stats_index, 0)
        self.assertLess(quick_actions_index, stats_index)
        sql, params = query_mock.call_args_list[-1].args[:2]
        self.assertIn('tt.day = %s AND tt.period = 1', sql)
        self.assertIn('a.subject_id = sub.id AND a.date = %s', sql)
        self.assertIn('t.school_id = %s', sql)
        self.assertEqual(params[0], date.today())
        self.assertEqual(params[-3:], (23, 23, 23))

    def test_first_period_attendance_status_distinguishes_partial_pending_and_upcoming(self):
        self.assertEqual(
            fa_routes._first_period_submission_status(
                {'student_count': 0, 'marked_count': 0, 'start_time': time(8, 0)},
                time(9, 0)
            ),
            'No active students'
        )
        self.assertEqual(
            fa_routes._first_period_submission_status(
                {'student_count': 20, 'marked_count': 5, 'start_time': time(8, 0)},
                time(9, 0)
            ),
            'Partial'
        )
        self.assertEqual(
            fa_routes._first_period_submission_status(
                {'student_count': 20, 'marked_count': 0, 'start_time': time(8, 0)},
                time(9, 0)
            ),
            'Not submitted'
        )
        self.assertEqual(
            fa_routes._first_period_submission_status(
                {'student_count': 20, 'marked_count': 0, 'start_time': time(10, 0)},
                time(9, 0)
            ),
            'Upcoming'
        )

    def test_admin_enrollment_verify_restricts_path_student_id_to_session_school(self):
        self.set_identity('IT_Admin')
        with patch.object(gr_routes, 'query', side_effect=[
            None,
        ]) as query_mock:
            response = self.client.get('/admin/enrollment/verify/901')

        self.assertEqual(response.status_code, 302)
        student_sql, student_params = query_mock.call_args_list[0].args[:2]
        self.assertIn('s.school_id = %s', student_sql)
        self.assertEqual(student_params, (901, 23))

    def test_admin_enrollment_registration_rejects_foreign_section_before_student_insert(self):
        self.set_identity('IT_Admin')
        with patch.object(gr_routes, 'query', side_effect=[
            [],
            None,
        ]) as query_mock:
            response = self.post_with_csrf('/admin/enrollment/register', {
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

    def test_finance_fee_structure_rejects_foreign_grade(self):
        self.set_identity('Finance')
        with patch.object(finance_routes, 'query', return_value=None) as query_mock:
            response = self.post_with_csrf('/finance/fees/set-structure', {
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

    def test_fee_reminder_queue_only_contains_filtered_students_in_current_school(self):
        self.set_identity('Finance')
        student = {
            'id': 701,
            'name': 'Student Example',
            'student_system_id': 'SS-701',
            'roll_number': '12',
            'parent_contact': '03001234567',
            'father_name': 'Parent Example',
            'section_name': 'A',
            'grade_id': 10,
            'grade_name': 'Grade 5',
            'fee_amount': 5000,
            'fee_status': 'Unpaid',
            'whatsapp_consent_status': 'OptedIn',
        }
        with patch.object(document_routes, 'query', side_effect=[
            {'defaulter_count': 1, 'total_expected': 5000, 'total_outstanding': 5000},
            [student],
            [],
            [],
        ]) as query_mock:
            response = self.client.get(
                '/defaulters?grade_id=10&section_id=22'
            )

        self.assertEqual(response.status_code, 200)
        aggregate, roster, grade, section = query_mock.call_args_list
        student_sql, student_params = roster.args[:2]
        self.assertIn('s.school_id = %s', student_sql)
        self.assertIn('u.school_id = %s', student_sql)
        self.assertIn('g.school_id = s.school_id', student_sql)
        self.assertEqual(student_params[:-2], aggregate.args[1])
        self.assertEqual(student_params[-6:], (23, 23, 10, 22, document_routes.STUDENT_PAGE_SIZE, 0))
        grade_sql, grade_params = grade.args[:2]
        self.assertIn('school_id = %s', grade_sql)
        self.assertEqual(grade_params, (23,))
        section_sql, section_params = section.args[:2]
        self.assertIn('g.school_id = %s', section_sql)
        self.assertEqual(section_params, (23,))
        self.assertIn(b'feeReminderSelectAll', response.data)
        self.assertIn(b'Send selected reminders', response.data)
        self.assertIn(b'<strong>Student Example</strong>', response.data)
        self.assertIn(b'https://wa.me/923001234567', response.data)


if __name__ == '__main__':
    unittest.main()
