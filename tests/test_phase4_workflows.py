import os
import io
import tempfile
import unittest
from datetime import date, datetime, time, timedelta
from pathlib import Path
from unittest.mock import patch
from werkzeug.datastructures import MultiDict

with patch.dict(os.environ, {'DEBUG': 'true', 'SECRET_KEY': 'test-secret-key-for-phase-four'}):
    with patch('database.connection.query'):
        import app as schoolsync_app

import routes.fa_routes as fa_routes
import routes.leave_workflow as leave_workflow
import routes.document_routes as document_routes
import routes.admin_routes as admin_routes
import routes.principal_routes as principal_routes
import routes.student_routes as student_routes
import routes.teacher_routes as teacher_routes


class TeacherDashboardScheduleTests(unittest.TestCase):
    def test_schedule_period_status_tracks_upcoming_active_and_completed_periods(self):
        cases = [
            (time(8, 44), 'upcoming'),
            (time(8, 45), 'in_progress'),
            (time(9, 29), 'in_progress'),
            (time(9, 30), 'completed'),
        ]
        for current_time, expected in cases:
            with self.subTest(current_time=current_time):
                self.assertEqual(
                    teacher_routes._schedule_period_status('08:45', '09:30', current_time),
                    expected
                )


class Phase4WorkflowTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        expiry_query_patch = patch.object(schoolsync_app, 'query', return_value=None)
        expiry_query_patch.start()
        self.addCleanup(expiry_query_patch.stop)
        self.client = schoolsync_app.app.test_client()

    def set_identity(self, user_id, role):
        with self.client.session_transaction() as session:
            session['user_id'] = user_id
            session['user_type'] = role
            session['school_id'] = 1
            session['_csrf_token'] = 'phase-four-test-token'

    def post_with_csrf(self, endpoint, data):
        return self.client.post(endpoint, data={**data, 'csrf_token': 'phase-four-test-token'})

    def test_teacher_can_submit_leave_from_my_leave_page(self):
        self.set_identity(70, 'Teacher')
        leave_date = (date.today() + timedelta(days=2)).isoformat()
        with patch.object(teacher_routes, 'get_teacher_id', return_value={
            'id': 18,
            'name': 'Synthetic Teacher',
        }), patch.object(
            teacher_routes, 'query',
            side_effect=[None, []],
        ) as query_mock, patch.object(
            teacher_routes,
            'transaction_with_insert_id',
            return_value=44,
        ) as insert_mock, patch.object(
            teacher_routes,
            'log_activity',
        ):
            response = self.post_with_csrf('/teacher/my-leave/submit', {
                'leave_date': leave_date,
                'leave_type': 'FullDay',
                'reason': 'Medical appointment',
            })

        self.assertEqual(response.status_code, 302)
        self.assertIn('/teacher/my-leave', response.headers['Location'])
        insert_sql = insert_mock.call_args.args[0][0][0]
        self.assertIn('INSERT INTO teacher_leave_requests', insert_sql)
        self.assertEqual(query_mock.call_args_list[0].args[1][0], 18)

    def test_admin_can_save_school_leave_thresholds(self):
        self.set_identity(40, 'IT_Admin')
        with patch.object(admin_routes, 'query', return_value={
            'student_fa_threshold_days': 2,
            'permanent_teacher_annual_days': 20,
            'contract_teacher_annual_days': 10,
        }), patch.object(admin_routes, 'transaction', return_value=True) as transaction_mock, patch.object(
            admin_routes, 'log_activity'
        ):
            page = self.client.get('/admin/leave-management')
            response = self.post_with_csrf('/admin/leave-management', {
                'student_fa_threshold_days': '3',
                'permanent_teacher_annual_days': '24',
                'contract_teacher_annual_days': '12',
            })

        self.assertEqual(page.status_code, 200)
        self.assertIn(b'Leave Management', page.data)
        self.assertIn(b'value="2"', page.data)
        self.assertEqual(response.status_code, 302)
        writes = transaction_mock.call_args.args[0]
        self.assertEqual(len(writes), 3)
        self.assertIn('INSERT INTO school_leave_policies', writes[0][0])
        self.assertEqual(writes[0][1], (1, 3, 24, 12, 40))
        self.assertIn("employment_type = 'Permanent'", writes[1][0])
        self.assertEqual(writes[1][1], (24, 40, 1))
        self.assertIn("employment_type = 'Contract'", writes[2][0])
        self.assertEqual(writes[2][1], (12, 40, 1))

    def test_admin_cannot_save_leave_thresholds_above_limit(self):
        self.set_identity(40, 'IT_Admin')
        with patch.object(admin_routes, 'transaction') as transaction_mock:
            response = self.post_with_csrf('/admin/leave-management', {
                'student_fa_threshold_days': '367',
                'permanent_teacher_annual_days': '24',
                'contract_teacher_annual_days': '12',
            })

        self.assertEqual(response.status_code, 302)
        transaction_mock.assert_not_called()
        with self.client.session_transaction() as session:
            self.assertIn('0 and 366', str(session.get('_flashes')))

    def test_fa_availability_queue_shows_teacher_course_summary(self):
        self.set_identity(50, 'FA')
        teachers = [{
            'id': 12,
            'name': 'Synthetic Teacher',
            'subject': 'Islamiyat',
            'status': 'Submitted',
            'submitted_at': None,
        }]
        assignments = [{
            'teacher_id': 12,
            'subject_name': 'Islamiyat',
            'grade_name': 'Grade 6',
            'section_name': 'A',
            'periods_per_week': 4,
        }]
        with patch.object(fa_routes, 'query', side_effect=[teachers, assignments]) as query_mock:
            response = self.client.get('/fa/teacher-availability')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Synthetic Teacher', response.data)
        self.assertIn(b'Grade 6 - A', response.data)
        self.assertIn(b'/fa/teachers/12/profile', response.data)
        self.assertEqual(query_mock.call_args_list[1].args[1], (1, 1))

    def test_fa_teacher_profile_shows_assignments_and_availability(self):
        self.set_identity(50, 'FA')
        teacher = {
            'id': 12,
            'name': 'Synthetic Teacher',
            'subject': 'Islamiyat',
            'qualification': 'M.A',
            'phone': '0300',
            'email': 'teacher@example.com',
            'username': 'teacher',
            'is_active': 1,
        }
        assignments = [{
            'id': 91,
            'subject_name': 'Islamiyat',
            'subject_type': 'Theory',
            'grade_name': 'Grade 6',
            'section_name': 'A',
            'periods_per_week': 4,
        }]
        with patch.object(fa_routes, 'query', side_effect=[
            teacher,
            assignments,
            [{'id': 20, 'subject_name': 'Islamiyat', 'grade_name': 'Grade 6'}],
            [{'id': 30, 'section_name': 'A', 'grade_name': 'Grade 6'}],
            [{'day': 'Monday', 'period': 1}],
            {'status': 'Submitted', 'submitted_at': None, 'reviewed_at': None},
        ]):
            response = self.client.get('/fa/teachers/12/profile')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Synthetic Teacher', response.data)
        self.assertIn(b'Grade 6', response.data)
        self.assertIn(b'Islamiyat', response.data)
        self.assertIn(b'Monday', response.data)

    def test_teacher_availability_page_opens_before_fa_grid_is_configured(self):
        self.set_identity(80, 'Teacher')
        with patch.object(teacher_routes, 'get_teacher_id', return_value={
            'id': 12,
            'name': 'Synthetic Teacher',
        }), patch.object(teacher_routes, 'query', side_effect=[
            [],
            [],
            [],
            None,
        ]):
            response = self.client.get('/teacher/availability')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Waiting for FA setup', response.data)
        self.assertIn(b'disabled', response.data)

    def test_teacher_availability_submission_notifies_fa(self):
        self.set_identity(80, 'Teacher')
        with patch.object(teacher_routes, 'get_teacher_id', return_value={
            'id': 12, 'name': 'Synthetic Teacher',
        }), patch.object(teacher_routes, 'query', side_effect=[
            [{'day': 'Monday'}],
            [{'period': 1, 'label': 'Period 1', 'start_time': '08:00', 'end_time': '08:45'}],
            [{'day': 'Monday', 'period_count': 1}],
        ]), patch.object(teacher_routes, 'transaction', return_value=True) as transaction_mock, patch.object(
            teacher_routes, 'notify_school_role'
        ) as notify_mock:
            response = self.post_with_csrf('/teacher/availability', {
                'available_slots': ['Monday|1'],
            })

        self.assertEqual(response.status_code, 302)
        statements = transaction_mock.call_args.args[0]
        self.assertIn('DELETE FROM teacher_availability', statements[0][0])
        self.assertIn('teacher_availability_submissions', statements[-2][0])
        self.assertEqual(statements[-2][1], (12, 1, 'Submitted', None))
        notify_mock.assert_called_once_with(
            1,
            'FA',
            'Synthetic Teacher submitted availability for timetable review.',
            'info',
            '/fa/teacher-availability',
        )

    def test_student_leave_form_previews_approval_route(self):
        self.set_identity(70, 'Student')
        with patch.object(student_routes, 'get_student_record', return_value={
            'id': 30, 'status': 'Active', 'section_id': 5, 'name': 'Synthetic Student'
        }), patch.object(student_routes, 'query', side_effect=[
            {'student_fa_threshold_days': 3},
            [],
        ]):
            response = self.client.get('/student/leave')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'id="leaveApprovalRoute"', response.data)
        self.assertIn(b'data-fa-threshold-days="3"', response.data)
        self.assertIn(b'Going to Faculty Advisor (FA)', response.data)
        self.assertIn(b'Going to Principal', response.data)
        self.assertIn(b'longer than 3 calendar days', response.data)
        self.assertIn(b'calendarDays <= faThresholdDays', response.data)

    def test_teacher_records_results_and_updates_existing_exam_rows(self):
        self.set_identity(80, 'Teacher')
        writes = []

        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 12}), patch.object(
            teacher_routes, 'query', side_effect=[
                {'id': 5},
                [{'id': 21}, {'id': 22}],
                [{'id': 90, 'student_id': 21}],
            ]
        ), patch.object(teacher_routes, 'transaction', side_effect=lambda statements: writes.extend(statements) or True), patch.object(
            teacher_routes, 'log_activity'
        ):
            response = self.post_with_csrf(
                '/teacher/course/3/4/save-results',
                {
                    'exam_type': 'Mid-Term',
                    'exam_date': '2026-10-15',
                    'total_marks': '50',
                    'student_ids': ['21', '22'],
                    'marks_21': '45.50',
                    'marks_22': '0',
                }
            )

        self.assertEqual(response.status_code, 302)
        self.assertEqual(len(writes), 2)
        self.assertTrue(writes[0][0].startswith('UPDATE results'))
        self.assertEqual(writes[0][1], (45.50, 50, 90, 21, 3, 4, 1, 1, 1))
        self.assertTrue(writes[1][0].startswith('INSERT INTO results'))
        self.assertEqual(writes[1][1], ('Mid-Term', 0, 50, date(2026, 10, 15), 3, 22, 4, 1, 1, 1))

    def test_teacher_cannot_enter_results_for_unassigned_or_forged_students(self):
        self.set_identity(80, 'Teacher')
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 12}), patch.object(
            teacher_routes, 'query', side_effect=[{'id': 5}, [{'id': 21}]]
        ), patch.object(teacher_routes, 'transaction') as transaction_mock:
            response = self.post_with_csrf(
                '/teacher/course/3/4/save-results',
                {
                    'exam_type': 'Quiz',
                    'exam_date': '2026-10-15',
                    'total_marks': '10',
                    'student_ids': ['21', '999'],
                    'marks_21': '8',
                    'marks_999': '7',
                }
            )

        self.assertEqual(response.status_code, 403)
        transaction_mock.assert_not_called()

        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 12}), patch.object(
            teacher_routes, 'query', return_value=None
        ), patch.object(teacher_routes, 'transaction') as transaction_mock:
            unauthorized_course = self.post_with_csrf(
                '/teacher/course/3/4/save-results',
                {
                    'exam_type': 'Quiz',
                    'exam_date': '2026-10-15',
                    'total_marks': '10',
                    'student_ids': ['21'],
                    'marks_21': '8',
                }
            )
        self.assertEqual(unauthorized_course.status_code, 403)
        transaction_mock.assert_not_called()

    def test_teacher_rejects_marks_above_total_and_reports_failed_save(self):
        self.set_identity(80, 'Teacher')
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 12}), patch.object(
            teacher_routes, 'query', side_effect=[{'id': 5}, [{'id': 21}]]
        ), patch.object(teacher_routes, 'transaction') as transaction_mock:
            invalid_marks = self.post_with_csrf(
                '/teacher/course/3/4/save-results',
                {
                    'exam_type': 'Quiz',
                    'exam_date': '2026-10-15',
                    'total_marks': '10',
                    'student_ids': ['21'],
                    'marks_21': '11',
                }
            )
        self.assertEqual(invalid_marks.status_code, 302)
        transaction_mock.assert_not_called()

        with self.client.session_transaction() as session:
            session['_csrf_token'] = 'phase-four-test-token'
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 12}), patch.object(
            teacher_routes, 'query', side_effect=[
                {'id': 5},
                [{'id': 21}],
                [],
            ]
        ), patch.object(teacher_routes, 'transaction', return_value=False):
            failed_save = self.post_with_csrf(
                '/teacher/course/3/4/save-results',
                {
                    'exam_type': 'Quiz',
                    'exam_date': '2026-10-15',
                    'total_marks': '10',
                    'student_ids': ['21'],
                    'marks_21': '8',
                }
            )
        self.assertEqual(failed_save.status_code, 302)
        with self.client.session_transaction() as session:
            self.assertIn('Results could not be saved', str(session.get('_flashes')))

    def test_approved_leave_only_marks_each_date_first_period_course(self):
        with patch.object(leave_workflow, 'query', return_value=[
            {'day': 'Thursday', 'subject_id': 7, 'teacher_id': 18, 'teacher_user_id': 80},
            {'day': 'Friday', 'subject_id': 9, 'teacher_id': 24, 'teacher_user_id': 81},
        ]) as query_mock:
            writes, courses = leave_workflow.approved_leave_attendance_effects(
                30, 5, date(2026, 10, 15), date(2026, 10, 16), 1
            )

        query_mock.assert_called_once()
        self.assertEqual(len(writes), 2)
        self.assertIn("attendance_duration = 'FullDay'", writes[0][0])
        self.assertIn('attendance_notes = NULL', writes[0][0])
        self.assertEqual([statement[1][:3] for statement in writes], [
            ('2026-10-15', 7, 18),
            ('2026-10-16', 9, 24),
        ])
        self.assertEqual([course['teacher_user_id'] for course in courses], [80, 81])

    def test_fa_leave_approval_updates_status_and_attendance_atomically(self):
        self.set_identity(50, 'FA')
        leave = {
            'id': 90,
            'student_id': 30,
            'user_id': 31,
            'section_id': 5,
            'from_date': date(2026, 10, 15),
            'to_date': date(2026, 10, 15),
            'student_name': 'Synthetic Student',
        }
        attendance_write = (
            'INSERT INTO attendance ...',
            (30, 5, 7, 18, '2026-10-15')
        )
        period_one_course = {
            'teacher_user_id': 88,
            'leave_date': date(2026, 10, 15),
        }
        statements = []
        with patch.object(fa_routes, 'query', side_effect=[leave, 1]) as query_mock, patch.object(
            fa_routes, 'approved_leave_attendance_effects',
            return_value=([attendance_write], [period_one_course])
        ), patch.object(fa_routes, 'notify_school_user') as notify_mock, patch.object(
            fa_routes, 'transaction', side_effect=lambda writes: statements.extend(writes) or True
        ):
            response = self.post_with_csrf(
                '/fa/leave-requests/respond',
                {'leave_id': '90', 'action': 'approve'}
            )

        self.assertEqual(response.status_code, 302)
        self.assertEqual(len(statements), 2)
        self.assertIn("reviewer_role = 'FA'", statements[0][0])
        self.assertEqual(statements[1], attendance_write)
        self.assertEqual(query_mock.call_count, 1)
        self.assertEqual(notify_mock.call_count, 2)
        self.assertEqual(notify_mock.call_args_list[1].args[0], 88)

    def test_teacher_cannot_approve_student_leave(self):
        self.set_identity(80, 'Teacher')
        with patch.object(teacher_routes, 'query') as query_mock, patch.object(
            teacher_routes, 'transaction'
        ) as transaction_mock:
            response = self.post_with_csrf(
                '/teacher/leave-requests/respond',
                {'leave_id': '90', 'action': 'approve'}
            )

        self.assertEqual(response.status_code, 302)
        query_mock.assert_not_called()
        transaction_mock.assert_not_called()

    def test_fa_rejects_unknown_leave_action_without_changing_records(self):
        self.set_identity(50, 'FA')
        with patch.object(fa_routes, 'query') as query_mock, patch.object(
            fa_routes, 'transaction'
        ) as transaction_mock:
            response = self.post_with_csrf(
                '/fa/leave-requests/respond',
                {'leave_id': '90', 'action': 'anything'}
            )

        self.assertEqual(response.status_code, 302)
        query_mock.assert_not_called()
        transaction_mock.assert_not_called()

    def test_leave_approval_warns_when_section_has_no_attendance_assignments(self):
        self.set_identity(50, 'FA')
        leave = {
            'id': 90,
            'student_id': 30,
            'user_id': 31,
            'section_id': None,
            'from_date': date(2026, 10, 15),
            'to_date': date(2026, 10, 15),
        }
        with patch.object(fa_routes, 'query', side_effect=[leave, 1]), patch.object(
            fa_routes, 'approved_leave_attendance_effects', return_value=([], [])
        ), patch.object(fa_routes, 'notify_school_user'), patch.object(
            fa_routes, 'transaction', return_value=True
        ):
            response = self.post_with_csrf(
                '/fa/leave-requests/respond',
                {'leave_id': '90', 'action': 'approve'}
            )

        self.assertEqual(response.status_code, 302)
        with self.client.session_transaction() as session:
            self.assertIn('no first-period timetable courses', str(session.get('_flashes')))

    def test_long_student_leave_saves_attachment_and_routes_to_principal(self):
        self.set_identity(70, 'Student')
        previous_upload_root = schoolsync_app.app.config.get('PRIVATE_DOCUMENTS_FOLDER')
        with tempfile.TemporaryDirectory() as upload_root:
            try:
                schoolsync_app.app.config['PRIVATE_DOCUMENTS_FOLDER'] = upload_root
                with patch.object(student_routes, 'get_student_record', return_value={
                    'id': 30, 'status': 'Active', 'section_id': 5, 'name': 'Synthetic Student'
                }), patch.object(student_routes, 'query', side_effect=[
                    {'student_fa_threshold_days': 2},
                    {'teacher_id': 18},
                    92,
                ]) as query_mock, patch.object(
                    student_routes, 'notify_school_role'
                ) as notify_mock:
                    response = self.post_with_csrf(
                        '/student/leave',
                        {
                            'from_date': '2026-10-15',
                            'to_date': '2026-10-17',
                            'reason': 'Synthetic reason',
                            'attachment': (io.BytesIO(b'%PDF-1.4\\nSynthetic attachment'), 'evidence.pdf'),
                        }
                    )

                self.assertEqual(response.status_code, 302)
                insert_call = query_mock.call_args_list[2]
                self.assertIn('reviewer_role', insert_call.args[0])
                self.assertEqual(insert_call.args[1][3], 'Principal')
                attachment_name = insert_call.args[1][4]
                self.assertTrue((Path(upload_root) / 'leave_attachments' / attachment_name).is_file())
                self.assertEqual(notify_mock.call_args.args[1], 'Principal')
            finally:
                if previous_upload_root is None:
                    schoolsync_app.app.config.pop('PRIVATE_DOCUMENTS_FOLDER', None)
                else:
                    schoolsync_app.app.config['PRIVATE_DOCUMENTS_FOLDER'] = previous_upload_root

    def test_two_day_student_leave_routes_to_fa(self):
        self.set_identity(70, 'Student')
        with patch.object(student_routes, 'get_student_record', return_value={
            'id': 30, 'status': 'Active', 'section_id': 5, 'name': 'Synthetic Student'
        }), patch.object(student_routes, 'query', side_effect=[
            {'student_fa_threshold_days': 2},
            {'teacher_id': 18},
            93,
        ]) as query_mock, patch.object(
            student_routes, 'notify_school_role'
        ) as notify_mock:
            response = self.post_with_csrf(
                '/student/leave',
                {
                    'from_date': '2026-10-15',
                    'to_date': '2026-10-16',
                    'reason': 'Synthetic reason',
                }
            )

        self.assertEqual(response.status_code, 302)
        self.assertEqual(query_mock.call_args_list[2].args[1][3], 'FA')
        self.assertEqual(notify_mock.call_args.args[1], 'FA')

    def test_student_leave_uses_admin_configured_fa_threshold(self):
        self.set_identity(70, 'Student')
        with patch.object(student_routes, 'get_student_record', return_value={
            'id': 30, 'status': 'Active', 'section_id': 5, 'name': 'Synthetic Student'
        }), patch.object(student_routes, 'query', side_effect=[
            {'student_fa_threshold_days': 3},
            {'teacher_id': 18},
            94,
        ]) as query_mock, patch.object(
            student_routes, 'notify_school_role'
        ) as notify_mock:
            response = self.post_with_csrf('/student/leave', {
                'from_date': '2026-10-15',
                'to_date': '2026-10-17',
                'reason': 'Synthetic reason',
            })

        self.assertEqual(response.status_code, 302)
        self.assertEqual(query_mock.call_args_list[2].args[1][3], 'FA')
        self.assertEqual(notify_mock.call_args.args[1], 'FA')

    def test_principal_approval_updates_leave_and_period_one_attendance(self):
        self.set_identity(60, 'Principal')
        leave = {
            'student_id': 30,
            'user_id': 31,
            'section_id': 5,
            'student_name': 'Synthetic Student',
            'from_date': date(2026, 10, 15),
            'to_date': date(2026, 10, 17),
        }
        attendance_write = ('INSERT INTO attendance ...', ('2026-10-15', 7, 18))
        period_one_course = {
            'teacher_user_id': 88,
            'leave_date': date(2026, 10, 15),
        }
        statements = []
        with patch.object(principal_routes, 'query', return_value=leave), patch.object(
            principal_routes, 'approved_leave_attendance_effects',
            return_value=([attendance_write], [period_one_course])
        ), patch.object(principal_routes, 'notify_school_user') as notify_mock, patch.object(
            principal_routes, 'notify_school_role'
        ) as role_notify, patch.object(
            principal_routes, 'transaction',
            side_effect=lambda writes: statements.extend(writes) or True
        ):
            response = self.post_with_csrf(
                '/principal/leave-requests/respond',
                {'leave_id': '90', 'action': 'approve'}
            )

        self.assertEqual(response.status_code, 302)
        self.assertEqual(len(statements), 2)
        self.assertIn("reviewer_role = 'Principal'", statements[0][0])
        self.assertEqual(statements[1], attendance_write)
        role_notify.assert_called_once()
        self.assertEqual(notify_mock.call_count, 2)
        self.assertEqual(notify_mock.call_args_list[1].args[0], 88)

    def test_leave_queues_render_and_fa_fee_link_is_hidden(self):
        self.set_identity(60, 'Principal')
        with patch.object(principal_routes, 'query', return_value=[]):
            principal_page = self.client.get('/principal/leave-requests')
        self.assertEqual(principal_page.status_code, 200)
        self.assertIn(b'Student Leave Requests', principal_page.data)

        self.set_identity(50, 'FA')
        with patch.object(fa_routes, 'query', return_value=[]):
            fa_page = self.client.get('/fa/leave-requests')
            fa_students_page = self.client.get('/fa/students')
        self.assertEqual(fa_page.status_code, 200)
        self.assertNotIn(b'Defaulters &amp; Fees', fa_page.data)
        self.assertEqual(fa_students_page.status_code, 200)
        self.assertNotIn(b'Report Card', fa_students_page.data)
        self.assertNotIn(b'Challan', fa_students_page.data)
        for removed_path in (
            b'href="/fa/students"',
            b'href="/fa/reports"',
            b'href="/documents"',
            b'href="/academic-analytics"',
            b'href="/parent-communication"',
        ):
            self.assertNotIn(removed_path, fa_page.data)

        self.set_identity(40, 'IT_Admin')
        with patch.object(document_routes, 'query', return_value=[]):
            admin_page = self.client.get('/documents?view=report-cards')
        self.assertEqual(admin_page.status_code, 200)
        self.assertIn(b'Documents Center', admin_page.data)
        self.assertIn(b'Report Cards', admin_page.data)
        self.assertIn(b'href="/documents"', admin_page.data)
        self.assertIn(b'report-cards#report-cards', admin_page.data)
        self.assertIn(b'id="report-cards"', admin_page.data)

    def test_teacher_cannot_download_an_unrelated_leave_attachment(self):
        self.set_identity(80, 'Teacher')
        leave = {
            'attachment_path': 'evidence.pdf',
            'status': 'Approved',
            'from_date': date(2026, 10, 15),
            'to_date': date(2026, 10, 15),
            'user_id': 31,
            'section_id': 5,
        }
        with tempfile.TemporaryDirectory() as upload_root:
            previous_upload_root = schoolsync_app.app.config.get('PRIVATE_DOCUMENTS_FOLDER')
            try:
                schoolsync_app.app.config['PRIVATE_DOCUMENTS_FOLDER'] = upload_root
                attachment_folder = Path(upload_root) / 'leave_attachments'
                attachment_folder.mkdir()
                (attachment_folder / 'evidence.pdf').write_bytes(b'%PDF-1.4\\nSynthetic attachment')
                with patch.object(student_routes, 'query', side_effect=[leave, {'id': 18}]), patch.object(
                    student_routes, 'teacher_is_first_period_for_leave', return_value=False
                ):
                    response = self.client.get('/student/leave/90/attachment')
                self.assertEqual(response.status_code, 404)

                with patch.object(student_routes, 'query', side_effect=[leave, {'id': 18}]), patch.object(
                    student_routes, 'teacher_is_first_period_for_leave', return_value=True
                ):
                    response = self.client.get('/student/leave/90/attachment')
                self.assertEqual(response.status_code, 200)
                self.assertTrue(response.headers['Content-Disposition'].startswith('attachment;'))
                response.close()
            finally:
                if previous_upload_root is None:
                    schoolsync_app.app.config.pop('PRIVATE_DOCUMENTS_FOLDER', None)
                else:
                    schoolsync_app.app.config['PRIVATE_DOCUMENTS_FOLDER'] = previous_upload_root

    def test_student_rejects_reversed_or_invalid_leave_dates(self):
        self.set_identity(70, 'Student')
        with patch.object(student_routes, 'get_student_record', return_value={
            'id': 30, 'status': 'Active', 'section_id': 5, 'name': 'Synthetic Student'
        }), patch.object(student_routes, 'query') as query_mock:
            reversed_dates = self.post_with_csrf(
                '/student/leave',
                {'from_date': '2026-10-16', 'to_date': '2026-10-15', 'reason': 'Synthetic reason'}
            )
            invalid_date = self.post_with_csrf(
                '/student/leave',
                {'from_date': 'not-a-date', 'to_date': '2026-10-16', 'reason': 'Synthetic reason'}
            )

        self.assertEqual(reversed_dates.status_code, 302)
        self.assertEqual(invalid_date.status_code, 302)
        query_mock.assert_not_called()


class PrincipalDashboardTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        expiry_query_patch = patch.object(schoolsync_app, 'query', return_value=None)
        expiry_query_patch.start()
        self.addCleanup(expiry_query_patch.stop)
        self.client = schoolsync_app.app.test_client()
        with self.client.session_transaction() as session:
            session.update({
                'user_id': 60,
                'user_type': 'Principal',
                'school_id': 1,
                '_csrf_token': 'principal-test-token',
            })

    def test_dashboard_cards_open_school_scoped_lists_and_attendance_details(self):
        section = {
            'id': 5, 'section_name': 'A', 'capacity': 20,
            'grade_id': 2, 'grade_name': 'Grade 8', 'student_count': 2,
        }
        student = {
            'id': 30, 'name': 'Synthetic Student', 'student_system_id': 'ST-30',
            'roll_number': '8', 'section_name': 'A', 'grade_name': 'Grade 8',
            'total_records': 10, 'present_records': 8, 'percentage': 80,
        }
        attendance_records = [
            {
                'id': 101, 'date': date.today(), 'status': 'Present',
                'attendance_duration': 'HalfDay', 'marked_at': datetime(2026, 11, 21, 8, 15),
                'student_id': 30, 'student_name': 'Synthetic Student',
                'student_system_id': 'ST-30', 'roll_number': '8',
                'section_name': 'A', 'grade_name': 'Grade 8',
                'subject_name': 'Math', 'teacher_name': 'Synthetic Teacher',
            },
            {
                'id': 102, 'date': date.today(), 'status': 'Late',
                'attendance_duration': 'FullDay', 'marked_at': datetime(2026, 11, 21, 8, 20),
                'student_id': 31, 'student_name': 'Another Student',
                'student_system_id': 'ST-31', 'roll_number': '9',
                'section_name': 'A', 'grade_name': 'Grade 8',
                'subject_name': 'English', 'teacher_name': 'Synthetic Teacher',
            },
        ]
        recorded_queries = []

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            recorded_queries.append((sql, params, fetch_one))
            if fetch_one:
                if 'COUNT(*) as total' in sql:
                    return {'total': 2, 'present': 1, 'absent': 0, 'late': 1, 'leave_count': 0}
                if 'COUNT(*) as count' in sql:
                    return {'count': 1}
                return {}
            if 'SELECT sec.id, sec.name as section_name' in sql:
                return [section]
            if 'SELECT st.section_id, sub.id as subject_id' in sql:
                return [{
                    'section_id': 5, 'subject_id': 7, 'subject_name': 'Math',
                    'type': 'Theory', 'teacher_id': 9, 'teacher_name': 'Synthetic Teacher',
                    'section_label': 'Grade 8 - A',
                }]
            if 'SELECT a.section_id, COUNT(*) as total' in sql:
                return [{'section_id': 5, 'total': 2, 'present': 1, 'absent': 0}]
            if 'SELECT a.id, a.date, a.status, a.attendance_duration' in sql:
                return attendance_records
            if 'SELECT t.id, t.name, t.subject, t.phone' in sql:
                return [{'id': 9, 'name': 'Synthetic Teacher', 'subject': 'Math'}]
            if 'SELECT s.id, s.name, s.student_system_id' in sql:
                return [student]
            return []

        with patch.object(principal_routes, 'query', side_effect=fake_query):
            response = self.client.get('/principal/dashboard')

        self.assertEqual(response.status_code, 200)
        self.assertNotIn(b'Board Marksheets', response.data)
        self.assertIn(b'href="#studentsTab"', response.data)
        self.assertIn(b'href="#teachersTab"', response.data)
        self.assertIn(b'href="#overviewTab"', response.data)
        self.assertIn(b'data-attendance-filter-link="Present"', response.data)
        self.assertIn(b'data-attendance-filter-link="Late"', response.data)
        self.assertIn(b'data-attendance-filter-link="All"', response.data)
        self.assertIn(b'Synthetic Student', response.data)
        self.assertIn(b'Another Student', response.data)
        self.assertIn(b'Half Day', response.data)
        self.assertIn(b'/documents/students/30', response.data)
        self.assertIn(b'08:15 AM', response.data)
        self.assertIn(b'10.0% full', response.data)
        student_query = next(sql for sql, _, _ in recorded_queries if 'SELECT s.id, s.name, s.student_system_id' in sql)
        attendance_query = next(sql for sql, _, _ in recorded_queries if 'SELECT a.id, a.date, a.status, a.attendance_duration' in sql)
        self.assertIn('s.school_id = %s', student_query)
        self.assertIn('s.school_id = %s', attendance_query)

    def test_admin_dashboard_cards_link_to_filtered_management_views(self):
        with self.client.session_transaction() as session:
            session['user_id'] = 40
            session['user_type'] = 'IT_Admin'
            session['school_id'] = 1
            session['_csrf_token'] = 'phase-four-test-token'
        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            return {'count': 0} if fetch_one else []
        with patch.object(admin_routes, 'query', side_effect=fake_query):
            response = self.client.get('/admin/dashboard')
        self.assertEqual(response.status_code, 200)
        self.assertIn(b'/admin/users?role=Student&amp;status=Active', response.data)
        self.assertIn(b'/admin/users?role=Teacher', response.data)
        self.assertIn(b'/admin/grades-sections', response.data)
        self.assertIn(b'/admin/users?role=Student&amp;status=PendingLogin', response.data)

    def test_admin_user_status_filter_uses_student_tenant_status(self):
        with self.client.session_transaction() as session:
            session['user_id'] = 40
            session['user_type'] = 'IT_Admin'
            session['school_id'] = 1
            session['_csrf_token'] = 'phase-four-test-token'
        with patch.object(admin_routes, 'query', return_value=[]) as query_mock:
            response = self.client.get('/admin/users?role=Student&status=Active')
        self.assertEqual(response.status_code, 200)
        first_sql = query_mock.call_args_list[0].args[0]
        first_params = query_mock.call_args_list[0].args[1]
        self.assertIn('AND s.status = %s', first_sql)
        self.assertIn('Active', first_params)

    def test_admin_dashboard_does_not_show_board_marksheets(self):
        with self.client.session_transaction() as session:
            session['user_type'] = 'IT_Admin'

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            return {'count': 0} if fetch_one else []

        with patch.object(admin_routes, 'query', side_effect=fake_query):
            response = self.client.get('/admin/dashboard')

        self.assertEqual(response.status_code, 200)
        self.assertNotIn(b'Board Marksheets', response.data)


class TimetableAutomationWorkflowTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        expiry_query_patch = patch.object(schoolsync_app, 'query', return_value=None)
        expiry_query_patch.start()
        self.addCleanup(expiry_query_patch.stop)
        self.client = schoolsync_app.app.test_client()

    def set_identity(self, user_id, role):
        with self.client.session_transaction() as session:
            session['user_id'] = user_id
            session['user_type'] = role
            session['school_id'] = 1
            session['_csrf_token'] = 'timetable-test-token'

    def test_schedule_setup_validates_shared_period_and_break_times(self):
        form = MultiDict([
            ('school_days', 'Monday'),
            ('school_days', 'Tuesday'),
            ('period_count', '2'),
            ('period_1_label', 'Period 1'),
            ('period_1_start', '08:00'),
            ('period_1_end', '08:45'),
            ('period_2_label', 'Period 2'),
            ('period_2_start', '09:00'),
            ('period_2_end', '09:45'),
            ('break_1_label', 'Recess'),
            ('break_1_after_period', '1'),
            ('break_1_start', '08:45'),
            ('break_1_end', '09:00'),
        ])

        statements, error = fa_routes._schedule_write_queries(form, 1)

        self.assertIsNone(error)
        self.assertEqual(sum('INSERT INTO school_timetable_periods' in sql for sql, _ in statements), 2)
        self.assertEqual(sum('INSERT INTO school_timetable_days' in sql for sql, _ in statements), 2)
        self.assertEqual(sum('INSERT INTO school_timetable_breaks' in sql for sql, _ in statements), 1)
        self.assertIn('DELETE FROM teacher_availability_submissions', statements[-2][0])

        form.setlist('break_1_end', ['09:05'])
        _, error = fa_routes._schedule_write_queries(form, 1)
        self.assertIn('must fit between Period 1 and Period 2', error)

    def test_simple_schedule_setup_calculates_period_times_and_break(self):
        form = MultiDict([
            ('school_days', 'Monday'),
            ('school_days', 'Friday'),
            ('period_count', '6'),
            ('day_Monday_period_count', '6'),
            ('day_Friday_period_count', '5'),
            ('school_start_time', '08:00'),
            ('period_duration_minutes', '40'),
            ('break_name', 'Lunch'),
            ('break_after_period', '4'),
            ('break_duration_minutes', '30'),
        ])

        statements, error = fa_routes._schedule_write_queries(form, 1)

        self.assertIsNone(error)
        period_rows = [
            params
            for sql, params in statements
            if 'INSERT INTO school_timetable_periods' in sql
        ]
        self.assertEqual(period_rows[0][3], '08:00')
        self.assertEqual(period_rows[0][4], '08:40')
        self.assertEqual(period_rows[3][3], '10:00')
        self.assertEqual(period_rows[3][4], '10:40')
        break_rows = [
            params
            for sql, params in statements
            if 'INSERT INTO school_timetable_breaks' in sql
        ]
        self.assertEqual(break_rows[0][2:], (4, '10:40', '11:10'))

    def test_fa_can_save_one_school_wide_period_grid(self):
        self.set_identity(50, 'FA')
        form = {
            'csrf_token': 'timetable-test-token',
            'action': 'save_schedule',
            'period_count': '2',
            'school_days': ['Monday', 'Tuesday'],
            'period_1_label': 'Period 1',
            'period_1_start': '08:00',
            'period_1_end': '08:45',
            'period_2_label': 'Period 2',
            'period_2_start': '09:00',
            'period_2_end': '09:45',
        }
        with patch.object(fa_routes, 'transaction', return_value=True) as transaction_mock:
            response = self.client.post('/fa/timetable', data=form)

        self.assertEqual(response.status_code, 302)
        statements = transaction_mock.call_args.args[0]
        period_insert_count = sum(
            'INSERT INTO school_timetable_periods' in sql
            for sql, _ in statements
        )
        day_insert_count = sum(
            'INSERT INTO school_timetable_days' in sql
            for sql, _ in statements
        )
        day_count_insert_count = sum(
            'INSERT INTO school_timetable_day_period_counts' in sql
            for sql, _ in statements
        )
        self.assertEqual(period_insert_count, 2)
        self.assertEqual(day_insert_count, 2)
        self.assertEqual(day_count_insert_count, 2)

    def test_fa_schedule_validation_error_preserves_submitted_grid_in_session(self):
        self.set_identity(50, 'FA')
        with patch.object(fa_routes, 'transaction') as transaction_mock:
            response = self.client.post('/fa/timetable', data={
                'csrf_token': 'timetable-test-token',
                'action': 'save_schedule',
                'period_count': '7',
                'school_days': ['Monday', 'Tuesday'],
                'period_1_label': 'Morning',
                'period_1_start': '08:00',
                'period_1_end': '08:45',
                'period_7_label': 'Period 7',
            })

        self.assertEqual(response.status_code, 302)
        transaction_mock.assert_not_called()
        with self.client.session_transaction() as session:
            draft = session.get('timetable_schedule_draft')
        self.assertEqual(draft['period_count'], 7)
        self.assertEqual(draft['school_days'], ['Monday', 'Tuesday'])
        self.assertEqual(draft['periods'][0]['label'], 'Morning')
        self.assertEqual(draft['periods'][0]['start_time'], '08:00')
        self.assertEqual(draft['periods'][6]['label'], 'Period 7')

    def test_fa_can_set_weekly_load_for_existing_course_assignment(self):
        self.set_identity(50, 'FA')
        with patch.object(fa_routes, 'query', side_effect=[
            {'id': 5},
            {'id': 33},
            None,
        ]), patch.object(fa_routes, 'transaction', return_value=True) as transaction_mock:
            response = self.client.post(
                '/fa/assign-courses',
                data={
                    'csrf_token': 'timetable-test-token',
                    'action': 'set_load',
                    'assignment_id': '33',
                    'periods_per_week': '4',
                }
            )

        self.assertEqual(response.status_code, 302)
        statement, params = transaction_mock.call_args.args[0][0]
        self.assertIn('INSERT INTO timetable_course_loads', statement)
        self.assertEqual(params, (33, 4, 50))

    def test_fa_timetable_screen_renders_school_setup_and_section_grid(self):
        self.set_identity(50, 'FA')
        with patch.object(fa_routes, 'query', side_effect=[
            [{'id': 1, 'grade_name': 'Grade 1', 'name': 'A'}],
            [{'day': 'Monday'}, {'day': 'Tuesday'}],
            [
                {'period': 1, 'label': 'Period 1', 'start_time': '08:00', 'end_time': '08:45'},
                {'period': 2, 'label': 'Period 2', 'start_time': '09:00', 'end_time': '09:45'},
            ],
            [{'label': 'Recess', 'after_period': 1, 'start_time': '08:45', 'end_time': '09:00'}],
            [{'day': 'Monday', 'period_count': 2}],
            [{
                'id': 7, 'day': 'Monday', 'period': 1, 'subject_name': 'Math',
                'teacher_name': 'Teacher One', 'start_time': '08:00', 'end_time': '08:45',
            }],
            [],
            [],
            None,
        ]):
            response = self.client.get('/fa/timetable')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'School Periods and Breaks', response.data)
        self.assertIn(b'Auto-generate Timetable', response.data)
        self.assertIn(b'Math', response.data)
        self.assertIn(b'Recess', response.data)

    def test_teacher_can_submit_availability_for_fa_review(self):
        self.set_identity(80, 'Teacher')
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 10, 'name': 'Teacher One'}), patch.object(
            teacher_routes, 'query', side_effect=[
                [{'day': 'Monday'}],
                [{'period': 1, 'label': 'Period 1', 'start_time': '08:00', 'end_time': '08:45'}],
                [{'day': 'Monday', 'period_count': 1}],
            ]
        ), patch.object(teacher_routes, 'transaction', return_value=True) as transaction_mock:
            response = self.client.post(
                '/teacher/availability',
                data={'csrf_token': 'timetable-test-token', 'available_slots': 'Monday|1'}
            )

        self.assertEqual(response.status_code, 302)
        writes = transaction_mock.call_args.args[0]
        self.assertTrue(any(
            statement.startswith('INSERT INTO teacher_availability ')
            for statement, _ in writes
        ))
        self.assertEqual(writes[-2][1], (10, 1, 'Submitted', None))

    def test_fa_can_review_and_edit_teacher_availability(self):
        self.set_identity(50, 'FA')
        with patch.object(fa_routes, 'query', side_effect=[
            {'id': 10, 'name': 'Teacher One', 'subject': 'Math', 'status': 'Submitted'},
            [{'day': 'Monday'}],
            [{'period': 1, 'label': 'Period 1', 'start_time': '08:00', 'end_time': '08:45'}],
            [],
            [{'day': 'Monday', 'period_count': 1}],
        ]):
            response = self.client.get('/fa/teacher-availability/10')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Teacher One', response.data)
        self.assertIn(b'Save and Mark Reviewed', response.data)

    def test_fa_availability_review_marks_submission_reviewed(self):
        self.set_identity(50, 'FA')
        with patch.object(fa_routes, 'query', side_effect=[
            {'id': 10, 'name': 'Teacher One', 'subject': 'Math', 'status': 'Submitted'},
            [{'day': 'Monday'}],
            [{'period': 1, 'label': 'Period 1', 'start_time': '08:00', 'end_time': '08:45'}],
            [{'day': 'Monday', 'period_count': 1}],
        ]), patch.object(fa_routes, 'transaction', return_value=True) as transaction_mock:
            response = self.client.post(
                '/fa/teacher-availability/10',
                data={'csrf_token': 'timetable-test-token', 'available_slots': 'Monday|1'}
            )

        self.assertEqual(response.status_code, 302)
        writes = transaction_mock.call_args.args[0]
        self.assertEqual(writes[-2][1], (10, 1, 'Reviewed', 50))
        self.assertIn('VALUES (%s, %s, %s, NOW(), NOW(), %s)', writes[-2][0])

    def test_student_timetable_uses_school_periods_and_displays_breaks(self):
        self.set_identity(70, 'Student')
        with patch.object(student_routes, 'get_student_record', return_value={
            'id': 30, 'status': 'Active', 'section_id': 5,
            'grade_name': 'Grade 1', 'section_name': 'A',
        }), patch.object(student_routes, 'query', side_effect=[
            [{'day': 'Monday'}],
            [{'period': 1, 'label': 'Morning Period', 'start_time': '08:00', 'end_time': '08:45'}],
            [{'label': 'Recess', 'after_period': 1, 'start_time': '08:45', 'end_time': '09:00'}],
            [{
                'day': 'Monday', 'period': 1, 'subject_name': 'Math',
                'teacher_name': 'Teacher One', 'start_time': '08:00', 'end_time': '08:45',
                'room_type': 'Classroom',
            }],
        ]):
            response = self.client.get('/student/timetable')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Morning Period', response.data)
        self.assertIn(b'Recess', response.data)
        self.assertIn(b'Math', response.data)

    def test_generated_draft_is_persisted_without_replacing_current_timetable(self):
        self.set_identity(50, 'FA')
        assignments = [{
            'assignment_id': 3, 'teacher_id': 10, 'section_id': 20, 'subject_id': 30,
            'periods_per_week': 1, 'subject_type': 'Theory', 'teacher_name': 'Teacher One',
            'subject_name': 'Math', 'grade_name': 'Grade 1', 'section_name': 'A', 'is_active': 1,
        }]
        with patch.object(fa_routes, 'query', side_effect=[
            [{'day': 'Monday'}],
            [{'period': 1, 'label': 'Period 1', 'start_time': '08:00', 'end_time': '08:45'}],
            assignments,
            [{'teacher_id': 10}],
            [{'teacher_id': 10, 'day': 'Monday', 'period': 1}],
            [{'day': 'Monday', 'period_count': 1}],
            None,
        ]), patch.object(
            fa_routes, 'transaction_with_insert_id', return_value=55
        ) as transaction_mock:
            draft_id, error = fa_routes._create_timetable_draft(1, 50)

        self.assertEqual(draft_id, 55)
        self.assertIsNone(error)
        statements = transaction_mock.call_args.args[0]
        self.assertIn('INSERT INTO timetable_generation_drafts', statements[0][0])
        draft_slot_sql = next(
            sql for sql, _ in statements
            if 'INSERT INTO timetable_draft_slots' in sql
        )
        self.assertIn('assignment_id, occurrence', draft_slot_sql)
        self.assertFalse(any('DELETE tt FROM timetable' in sql for sql, _ in statements))

    def test_failed_publish_preserves_current_timetable(self):
        with patch.object(fa_routes, 'query', side_effect=[
            {'id': 55, 'unplaced_count': 1},
            {'total': 1},
        ]), patch.object(fa_routes, 'transaction', return_value=False) as transaction_mock:
            published, message = fa_routes._publish_timetable_draft(1, 55)

        self.assertFalse(published)
        self.assertIn('current schedule was kept', message)
        statements = transaction_mock.call_args.args[0]
        self.assertIn('DELETE tt FROM timetable', statements[0][0])
        self.assertIn('INSERT INTO timetable', statements[1][0])


if __name__ == '__main__':
    unittest.main()
