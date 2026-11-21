import unittest
import tempfile
from pathlib import Path
from unittest.mock import patch

from app import app
from routes import document_routes, gr_routes, notice_routes, student_routes, teacher_routes
from routes.academic_helpers import evaluate_percentage, grade_level_from_name


class DocumentWorkflowTestCase(unittest.TestCase):
    def setUp(self):
        self.app = app
        self.app.testing = True
        self.client = self.app.test_client()
        with self.client.session_transaction() as sess:
            sess['user_id'] = 7
            sess['username'] = 'registrar'
            sess['user_type'] = 'IT_Admin'
            sess['school_id'] = 42
            sess['_csrf_token'] = 'document-workflow-test-token'

    def post_with_csrf(self, path, data):
        return self.client.post(
            path,
            data=dict(data, csrf_token='document-workflow-test-token')
        )

    def test_configurable_grading_uses_legacy_and_sindh_10_point_scales(self):
        legacy = evaluate_percentage(33, 100, 9, '2025-26', 'External')
        new_scale = evaluate_percentage(40, 100, 9, '2026-27', 'External')
        new_fail = evaluate_percentage(39, 100, 9, '2026-27', 'External')
        next_year = evaluate_percentage(40, 100, 10, '2027-28', 'External')

        self.assertEqual(legacy['scheme'], 'LEGACY_SINDH_7_POINT')
        self.assertTrue(legacy['passed'])
        self.assertEqual(new_scale['scheme'], 'SINDH_10_POINT_2026')
        self.assertTrue(new_scale['passed'])
        self.assertFalse(new_fail['passed'])
        self.assertTrue(next_year['passed'])

    def test_grade_level_parser_supports_digits_and_roman_names(self):
        self.assertEqual(grade_level_from_name('Class 9'), 9)
        self.assertEqual(grade_level_from_name('Grade 12'), 12)
        self.assertEqual(grade_level_from_name('HSSC XI'), 11)

    def test_documents_search_is_school_scoped_paginated_and_prefix_based(self):
        with patch.object(document_routes, 'query') as query:
            query.side_effect = [
                {'total': 26},
                [{
                    'id': 5,
                    'name': 'Ali Ahmad',
                    'student_system_id': 'ST-5',
                    'roll_number': '15',
                    'parent_contact': None,
                    'father_name': None,
                    'section_name': 'A',
                    'grade_name': 'Class 9',
                }],
                [],
                [
                    {'id': 6, 'name': 'A', 'grade_id': 10, 'grade_name': 'Grade 10'},
                    {'id': 8, 'name': 'C', 'grade_id': 10, 'grade_name': 'Grade 10'},
                    {'id': 9, 'name': 'A', 'grade_id': 8, 'grade_name': 'Class 8'},
                    {'id': 10, 'name': 'B', 'grade_id': 8, 'grade_name': 'Class 8'},
                    {'id': 7, 'name': 'C', 'grade_id': 8, 'grade_name': 'Class 8'},
                ],
            ]
            response = self.client.get('/documents?search=Ali&page=2&month=2026-03')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Ali Ahmad', response.data)
        self.assertIn(b'Profile &amp; Certificates', response.data)
        self.assertIn(b'type="month"', response.data)
        self.assertIn(b'value="2026-03"', response.data)
        self.assertIn(b'>10A</option>', response.data)
        self.assertIn(b'>10C</option>', response.data)
        self.assertIn(b'>8A</option>', response.data)
        self.assertIn(b'>8B</option>', response.data)
        self.assertIn(b'>8C</option>', response.data)
        self.assertIn(b'data-grade-id="10"', response.data)
        self.assertIn(b'data-grade-id="8"', response.data)
        self.assertIn(b"gradeSelect.addEventListener('change', filterSections)", response.data)
        self.assertIn(b'class="form-group documents-month-filter"', response.data)
        self.assertNotIn(b'Academic Analytics', response.data)
        self.assertNotIn(b'Board Marksheets', response.data)
        count_sql, count_params = query.call_args_list[0].args[:2]
        self.assertIn('s.school_id = %s', count_sql)
        self.assertEqual(count_params[0], 42)
        self.assertEqual(count_params[-3:], ('Ali%', 'Ali%', 'Ali%'))
        self.assertIn('LIMIT %s OFFSET %s', query.call_args_list[1].args[0])
        self.assertIn('sec.grade_id, g.name AS grade_name', query.call_args_list[3].args[0])

    def test_report_card_renders_mobile_layout_and_direct_pdf_download(self):
        student = {
            'id': 5,
            'school_id': 42,
            'name': 'Ali Ahmad',
            'student_system_id': 'ST-5',
            'roll_number': '15',
            'father_name': 'Ahmad Khan',
            'grade_name': 'Class 10',
            'section_name': 'A',
        }
        result = {
            'subject_name': 'Mathematics',
            'marks_obtained': 85,
            'total_marks': 100,
        }
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, 'query', return_value=[result]):
            response = self.client.get('/report-card/5')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'class="marks-mobile"', response.data)
        self.assertIn(b'id="downloadPdfBtn"', response.data)
        self.assertIn(b'html2canvas.min.js', response.data)
        self.assertIn(b'Mathematics', response.data)

    def test_student_profile_shows_certificate_receipt_and_marksheet_controls(self):
        student = {
            'id': 5,
            'school_id': 42,
            'name': 'Ali Ahmad',
            'student_system_id': 'ST-5',
            'roll_number': '15',
            'father_name': 'Ahmad Khan',
            'parent_contact': '03001234567',
            'grade_name': 'Class 10',
            'section_name': 'A',
            'status': 'Active',
        }
        certificate = {
            'id': 19,
            'certificate_number': 'SS-2026-PAS-0005-ABC123',
            'certificate_type': 'Pass',
            'issued_date': None,
            'received_by_name': None,
            'received_by_role': None,
            'received_at': None,
        }
        batch = {
            'id': 3,
            'board_name': 'BISE Lahore',
            'academic_session': '2025-26',
            'class_level': '10',
            'batch_reference': 'B-10',
            'remaining_count': 4,
        }
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, 'query', side_effect=[[certificate], [], [batch]]) as query:
            response = self.client.get('/documents/students/5?tab=certificates')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Certificates &amp; Marksheets', response.data)
        self.assertIn(b'Mark received', response.data)
        self.assertIn(b'BISE Lahore', response.data)
        self.assertIn('s.school_id = %s', query.call_args_list[0].args[0])
        self.assertEqual(query.call_args_list[0].args[1], (42, 5))

    def test_staff_can_add_previous_school_history(self):
        student = {
            'id': 5,
            'school_id': 42,
            'name': 'Ali Ahmad',
            'status': 'Active',
        }
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, '_can_view_student', return_value=True), \
                patch.object(document_routes, 'query', return_value=31) as query, \
                patch.object(document_routes, 'log_activity'):
            response = self.post_with_csrf(
                '/documents/students/5?tab=previous-history',
                {
                    'previous_school': 'Old School',
                    'previous_grade': 'Grade 7',
                    'academic_year': '2024-25',
                    'record_type': 'Assignment',
                    'subject_name': 'Mathematics',
                    'title': 'Fractions assignment',
                    'record_date': '2025-02-14',
                    'marks_obtained': '18',
                    'total_marks': '20',
                    'details': 'Imported by school staff',
                },
            )

        self.assertEqual(response.status_code, 302)
        self.assertIn('tab=previous-history', response.headers['Location'])
        insert_sql, insert_params = query.call_args.args[:2]
        self.assertIn('INSERT INTO student_previous_academic_records', insert_sql)
        self.assertEqual(insert_params[:11], (
            'Old School', 'Grade 7', '2024-25', 'Assignment', 'Mathematics',
            'Fractions assignment', document_routes.date(2025, 2, 14),
            'Imported by school staff', document_routes.Decimal('18'),
            document_routes.Decimal('20'), None,
        ))

    def test_staff_cannot_add_subject_record_without_subject(self):
        student = {'id': 5, 'school_id': 42, 'status': 'Active'}
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, '_can_view_student', return_value=True), \
                patch.object(document_routes, 'query') as query:
            response = self.post_with_csrf(
                '/documents/students/5?tab=previous-history',
                {
                    'previous_school': 'Old School',
                    'record_type': 'Assignment',
                    'title': 'Fractions assignment',
                },
            )

        self.assertEqual(response.status_code, 302)
        query.assert_not_called()

    def test_staff_can_assign_standard_stream_to_class_eleven_student(self):
        student = {'id': 5, 'school_id': 42, 'grade_name': 'Class 11'}
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, '_can_view_student', return_value=True), \
                patch.object(document_routes, 'transaction', return_value=True) as transaction, \
                patch.object(document_routes, 'log_activity'):
            response = self.post_with_csrf(
                '/documents/students/5/stream',
                {'academic_stream': 'Pre-Medical'},
            )

        self.assertEqual(response.status_code, 302)
        sql, params = transaction.call_args.args[0][0]
        self.assertIn('UPDATE students SET academic_stream = %s', sql)
        self.assertEqual(params, ('Pre-Medical', 5, 42))

    def test_staff_cannot_assign_stream_outside_class_eleven_or_twelve(self):
        student = {'id': 5, 'school_id': 42, 'grade_name': 'Class 10'}
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, '_can_view_student', return_value=True), \
                patch.object(document_routes, 'transaction') as transaction:
            response = self.post_with_csrf(
                '/documents/students/5/stream',
                {'academic_stream': 'Commerce'},
            )

        self.assertEqual(response.status_code, 302)
        transaction.assert_not_called()

    def test_student_sees_only_own_previous_school_history(self):
        with self.client.session_transaction() as sess:
            sess['user_type'] = 'Student'
        student = {
            'id': 5,
            'status': 'Active',
            'name': 'Ali Ahmad',
            'grade_name': 'Grade 8',
            'section_name': 'A',
        }
        records = [{
            'id': 31,
            'previous_school': 'Old School',
            'previous_grade': 'Grade 7',
            'academic_year': '2024-25',
            'record_type': 'Result',
            'subject_name': 'Mathematics',
            'title': 'Annual result',
            'record_date': None,
            'details': 'Completed',
            'marks_obtained': 85,
            'total_marks': 100,
            'file_path': None,
        }]
        with patch.object(student_routes, 'get_student_record', return_value=student), \
                patch.object(student_routes, 'query', side_effect=[records, {
                    'previous_school': 'Old School',
                    'previous_grade': 'Grade 7',
                }]) as query:
            response = self.client.get('/student/previous-records')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Annual result', response.data)
        self.assertIn(b'Mathematics', response.data)
        self.assertIn('WHERE student_id = %s AND school_id = %s', query.call_args_list[0].args[0])
        self.assertEqual(query.call_args_list[0].args[1], (5, 42))

    def test_student_course_shows_matching_previous_subject_records(self):
        with self.client.session_transaction() as sess:
            sess['user_type'] = 'Student'
        student = {
            'id': 5,
            'status': 'Active',
            'section_id': 8,
            'grade_name': 'Grade 8',
            'section_name': 'A',
        }
        course = {
            'subject_id': 12,
            'subject_name': 'Mathematics',
            'subject_type': 'Core',
            'section_name': 'A',
            'grade_name': 'Grade 8',
            'teacher_name': 'Teacher One',
        }
        previous_record = {
            'id': 31,
            'previous_school': 'Old School',
            'previous_grade': 'Grade 7',
            'academic_year': '2024-25',
            'record_type': 'Assignment',
            'subject_name': 'mathematics',
            'title': 'Fractions assignment',
            'record_date': None,
            'details': 'Completed',
            'marks_obtained': 18,
            'total_marks': 20,
            'file_path': 'private/previous_academic_records/history.pdf',
        }
        with patch.object(student_routes, 'get_student_record', return_value=student), \
                patch.object(student_routes, 'query', side_effect=[
                    [course], [], [], [previous_record],
                ]) as query:
            response = self.client.get('/student/course/12')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Previous Mathematics Records', response.data)
        self.assertIn(b'Fractions assignment', response.data)
        self.assertIn(b'/documents/students/5/previous-records/31/file', response.data)
        history_sql, history_params = query.call_args_list[3].args[:2]
        self.assertIn('LOWER(TRIM(subject_name)) = LOWER(TRIM(%s))', history_sql)
        self.assertEqual(history_params, (5, 42, 'Mathematics'))

    def test_student_can_download_only_own_previous_record_attachment(self):
        with self.client.session_transaction() as sess:
            sess['user_type'] = 'Student'
        student = {
            'id': 5,
            'user_id': 7,
            'school_id': 42,
        }
        with tempfile.TemporaryDirectory() as private_dir:
            record_directory = Path(private_dir) / 'previous_academic_records'
            record_directory.mkdir()
            (record_directory / 'history.pdf').write_bytes(b'%PDF-1.7 synthetic history')
            with patch.dict(self.app.config, {'PRIVATE_DOCUMENTS_FOLDER': private_dir}), \
                    patch.object(document_routes, '_load_student', return_value=student), \
                    patch.object(document_routes, 'query', return_value={
                        'file_path': 'private/previous_academic_records/history.pdf',
                    }) as query:
                response = self.client.get('/documents/students/5/previous-records/31/file')
                self.assertEqual(response.status_code, 200)
                self.assertIn(b'%PDF-1.7 synthetic history', response.data)
                self.assertIn(
                    'WHERE id = %s AND student_id = %s AND school_id = %s',
                    query.call_args.args[0]
                )
                self.assertEqual(query.call_args.args[1], (31, 5, 42))
                response.close()

            with patch.object(document_routes, '_load_student', return_value=None), \
                    patch.object(document_routes, 'query') as query:
                response = self.client.get('/documents/students/6/previous-records/31/file')

        self.assertEqual(response.status_code, 404)
        query.assert_not_called()

    def test_student_document_upload_file_picker_is_labelled_and_touch_friendly(self):
        with patch.object(gr_routes, 'query', return_value=[]):
            response = self.client.get('/admin/enrollment/upload-docs')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'for="studentDocumentFile"', response.data)
        self.assertIn(b'id="studentDocumentFile"', response.data)
        self.assertIn(b'class="form-control gr-document-file-input"', response.data)

    def test_certificate_verification_keeps_admin_sidebar_but_public_lookup_standalone(self):
        with patch.object(document_routes, 'query', return_value=None):
            admin_response = self.client.get('/verify/certificate?cert_number=missing')
            self.assertEqual(admin_response.status_code, 200)
            self.assertIn(b'class="certificate-verify-page staff"', admin_response.data)
            self.assertIn(b'href="/admin/users"', admin_response.data)

            with self.client.session_transaction() as sess:
                sess.pop('user_type', None)
            public_response = self.client.get('/verify/certificate')

        self.assertEqual(public_response.status_code, 200)
        self.assertIn(b'class="certificate-verify-page public"', public_response.data)
        self.assertNotIn(b'href="/admin/users"', public_response.data)

    def test_certificate_receipt_records_logged_in_staff(self):
        student = {'id': 5, 'school_id': 42}
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, 'query', side_effect=[{'id': 19}, None, 31]) as query:
            response = self.post_with_csrf(
                '/documents/students/5/certificates/19/received',
                {'mark_received': 'yes'},
            )

        self.assertEqual(response.status_code, 302)
        self.assertIn('/documents/students/5?tab=certificates', response.headers['Location'])
        insert_sql, insert_params = query.call_args_list[2].args[:2]
        self.assertIn('INSERT INTO student_certificate_receipts', insert_sql)
        self.assertEqual(insert_params, (42, 5, 19, 7, 'registrar', 'IT_Admin'))

    def test_pass_certificate_requires_verified_result_before_issuing(self):
        student = {
            'id': 5,
            'name': 'Ali Ahmad',
            'student_system_id': 'ST-5',
            'school_id': 42,
            'school_name': 'Example School',
        }
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, 'query') as query:
            response = self.post_with_csrf(
                '/certificate/5?type=Pass',
                {
                    'academic_session': '2025-26',
                    'result_details': 'Class 10 annual board examination',
                },
            )

        self.assertEqual(response.status_code, 400)
        self.assertIn(b'pass result against an official result sheet', response.data)
        query.assert_not_called()

    def test_marksheet_collection_records_actor_and_rejects_duplicate_capacity(self):
        with patch.object(document_routes, 'query', side_effect=[
            {'id': 3, 'class_level': '9', 'total_marksheets': 5},
            [{'id': 9, 'name': 'Class 9'}],
            {'id': 12},
        ]), patch.object(document_routes, 'transaction', return_value=False) as transaction:
            response = self.post_with_csrf(
                '/board-marksheets/3/collect',
                {
                    'student_id': '12',
                    'search': 'Ali',
                    'student_page': '1',
                    'return_to': 'student-profile',
                },
            )

        self.assertEqual(response.status_code, 302)
        self.assertIn('/documents/students/12?tab=certificates', response.headers['Location'])
        self.assertTrue(transaction.call_args.kwargs['require_affected_rows'])
        statements = transaction.call_args.args[0]
        self.assertIn('collected_count < total_marksheets', statements[0][0])
        self.assertEqual(statements[1][1][4:], ('registrar', 'IT_Admin'))

    def test_pass_certificate_preview_does_not_issue_document(self):
        student = {
            'id': 5,
            'name': 'Ali Ahmad',
            'student_system_id': 'ST-5',
            'school_id': 42,
            'school_name': 'Example School',
        }
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, 'query') as query:
            response = self.client.get('/certificate/5?type=Pass')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'pass result against an official result sheet', response.data)
        query.assert_not_called()

    def test_admission_certificate_post_records_issuer_and_session(self):
        student = {
            'id': 5,
            'name': 'Ali Ahmad',
            'student_system_id': 'ST-5',
            'school_id': 42,
            'school_name': 'Example School',
        }
        with patch.object(document_routes, '_load_student', return_value=student), \
                patch.object(document_routes, 'query', side_effect=[{'total': 0, 'present': 0}, 19]) as query:
            response = self.post_with_csrf(
                '/certificate/5?type=Admission',
                {'academic_session': '2025-26', 'reason': 'Admission confirmation'},
            )

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Admission Letter', response.data)
        self.assertIn('academic_session', query.call_args_list[1].args[0])
        self.assertEqual(query.call_args_list[1].args[1][5], '2025-26')

    def test_staff_can_save_board_roll_and_subject_results(self):
        batch = {
            'id': 3,
            'school_id': 42,
            'class_level': '9',
            'board_name': 'BISE Lahore',
            'academic_session': '2025-26',
            'publication_id': 70,
            'published_at': None,
        }
        student = {'id': 5, 'name': 'Ali Ahmad'}
        with patch.object(document_routes, 'query', side_effect=[
            batch, batch, student, None, None, 55,
        ]) as query, patch.object(
            document_routes, '_grade_ids_for_level', return_value=[9]
        ), patch.object(
            document_routes, '_ensure_board_result_publication',
            return_value={'id': 70, 'published_at': None}
        ), patch.object(
            document_routes, 'transaction', return_value=True
        ) as transaction, patch.object(document_routes, 'log_activity'):
            response = self.post_with_csrf(
                '/board-marksheets/3/results/5',
                {
                    'external_roll_number': 'BISE-90015',
                    'subject_name': ['Mathematics', 'Physics'],
                    'marks_obtained': ['82', '76'],
                    'total_marks': ['100', '100'],
                },
            )

        self.assertEqual(response.status_code, 302)
        self.assertIn('/board-marksheets/3/results', response.headers['Location'])
        self.assertIn('INSERT INTO board_result_candidates', query.call_args_list[5].args[0])
        self.assertEqual(query.call_args_list[5].args[1][2], 'BISE-90015')
        writes = transaction.call_args.args[0]
        self.assertEqual(len(writes), 3)
        self.assertIn('DELETE FROM board_result_entries', writes[0][0])
        self.assertTrue(all('INSERT INTO board_result_entries' in sql for sql, _ in writes[1:]))
        self.assertEqual(
            writes[1][1][2:],
            (
                'Mathematics',
                None,
                None,
                document_routes.Decimal('82'),
                document_routes.Decimal('100'),
                'A-1',
                'A-1',
            )
        )

    def test_board_results_publish_only_after_class_results_are_complete(self):
        batch = {
            'id': 3,
            'school_id': 42,
            'class_level': '9',
            'board_name': 'BISE Lahore',
            'academic_session': '2025-26',
            'publication_id': 70,
            'published_at': None,
        }
        with patch.object(document_routes, 'query', side_effect=[
            batch, batch, {'total': 2}, {'total': 1},
        ]), patch.object(
            document_routes, '_grade_ids_for_level', return_value=[9]
        ), patch.object(
            document_routes, '_ensure_board_result_publication',
            return_value={'id': 70, 'published_at': None}
        ), patch.object(document_routes, 'transaction') as transaction:
            response = self.post_with_csrf(
                '/board-marksheets/3/results/publish',
                {},
            )

        self.assertEqual(response.status_code, 302)
        transaction.assert_not_called()
        with self.client.session_transaction() as sess:
            self.assertIn('1 of 2 complete', str(sess.get('_flashes')))

    def test_completed_board_results_publish_grade_notice(self):
        batch = {
            'id': 3,
            'school_id': 42,
            'class_level': '9',
            'board_name': 'BISE Lahore',
            'academic_session': '2025-26',
            'publication_id': 70,
            'published_at': None,
        }
        with patch.object(document_routes, 'query', side_effect=[
            batch, batch, {'total': 2}, {'total': 2},
        ]), patch.object(
            document_routes, '_grade_ids_for_level', return_value=[9]
        ), patch.object(
            document_routes, '_ensure_board_result_publication',
            return_value={'id': 70, 'published_at': None}
        ), patch.object(
            document_routes, 'transaction', return_value=True
        ) as transaction, patch.object(document_routes, 'log_activity'):
            response = self.post_with_csrf(
                '/board-marksheets/3/results/publish',
                {},
            )

        self.assertEqual(response.status_code, 302)
        writes = transaction.call_args.args[0]
        self.assertIn('INSERT INTO announcements', writes[0][0])
        self.assertEqual(writes[0][1], (
            42,
            'Class 9 Board Results Available',
            'BISE Lahore results for class 9 (2025-26) are now available in the student portal.',
            7,
            9,
        ))
        self.assertIn('SET published_at = NOW()', writes[1][0])

    def test_student_notice_list_is_scoped_to_its_grade_and_section(self):
        with self.client.session_transaction() as sess:
            sess['user_type'] = 'Student'
        with patch.object(notice_routes, 'query', side_effect=[
            {'section_id': 8, 'grade_id': 9},
            [],
            [],
            [],
        ]) as query, patch.object(
            notice_routes, 'render_template', return_value='notices'
        ):
            response = self.client.get('/notices/')

        self.assertEqual(response.status_code, 200)
        notices_sql, notices_params = query.call_args_list[1].args[:2]
        self.assertIn('a.grade_id = %s', notices_sql)
        self.assertIn('a.section_id = %s', notices_sql)
        self.assertEqual(notices_params[:4], (42, 'Student', 9, 8))

    def test_teacher_cannot_record_final_term_results_for_board_classes(self):
        with self.client.session_transaction() as sess:
            sess['user_type'] = 'Teacher'
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 4}), \
                patch.object(teacher_routes, 'query', return_value={
                    'id': 12,
                    'grade_name': 'Class 9',
                }) as query, patch.object(teacher_routes, 'transaction') as transaction:
            response = self.post_with_csrf(
                '/teacher/course/12/8/save-results',
                {
                    'exam_type': 'Final-Term',
                    'exam_date': '2026-11-20',
                    'total_marks': '100',
                },
            )

        self.assertEqual(response.status_code, 302)
        query.assert_called_once()
        transaction.assert_not_called()

    def test_fee_reminder_send_requires_explicit_confirmation(self):
        self.app.config.update({
            'WHATSAPP_ACCESS_TOKEN': 'test-token',
            'WHATSAPP_PHONE_NUMBER_ID': '123456789',
            'WHATSAPP_GRAPH_API_VERSION': 'v22.0',
            'WHATSAPP_FEE_TEMPLATE': 'school_fee_reminder',
            'WHATSAPP_TEMPLATE_LANGUAGE': 'en',
        })
        with patch.object(document_routes, 'query') as query:
            response = self.post_with_csrf(
                '/fee-reminders/send',
                {'month': 'Oct 2026', 'student_ids': ['5']},
            )

        self.assertEqual(response.status_code, 302)
        query.assert_not_called()

    def test_fee_reminder_sends_only_currently_opted_in_recipients(self):
        self.app.config.update({
            'WHATSAPP_ACCESS_TOKEN': 'test-token',
            'WHATSAPP_PHONE_NUMBER_ID': '123456789',
            'WHATSAPP_GRAPH_API_VERSION': 'v22.0',
            'WHATSAPP_FEE_TEMPLATE': 'school_fee_reminder',
            'WHATSAPP_TEMPLATE_LANGUAGE': 'en',
        })
        recipient = {
            'id': 5,
            'name': 'Ali Ahmad',
            'parent_contact': '03001234567',
            'fee_amount': 5000,
            'school_name': 'Example School',
        }
        with patch.object(document_routes, '_fee_roster_sql', return_value=('SELECT 1', [])), \
                patch.object(document_routes, 'query', side_effect=[[recipient], 17]), \
                patch.object(document_routes, 'transaction', return_value=True) as transaction, \
                patch.object(document_routes, '_send_fee_template', return_value=(True, 'wamid.test', None)) as send:
            response = self.post_with_csrf(
                '/fee-reminders/send',
                {
                    'month': 'Oct 2026',
                    'student_ids': ['5'],
                    'confirm_send': 'yes',
                },
            )

        self.assertEqual(response.status_code, 302)
        self.assertEqual(send.call_args.args[:5], (
            '923001234567', 'Ali Ahmad', 'Oct 2026', 5000, 'Example School'
        ))
        self.assertIn("SET status = 'Sent'", transaction.call_args.args[0][0][0])

    def test_whatsapp_template_sender_uses_approved_template_parameters(self):
        api_config = {
            'WHATSAPP_ACCESS_TOKEN': 'private-test-token',
            'WHATSAPP_PHONE_NUMBER_ID': '123456789',
            'WHATSAPP_GRAPH_API_VERSION': 'v22.0',
            'WHATSAPP_FEE_TEMPLATE': 'school_fee_reminder',
            'WHATSAPP_TEMPLATE_LANGUAGE': 'en',
        }
        response_data = {'messages': [{'id': 'wamid.test'}]}
        with patch.object(document_routes.requests, 'post') as post:
            post.return_value.ok = True
            post.return_value.json.return_value = response_data
            result = document_routes._send_fee_template(
                '923001234567', 'Ali Ahmad', 'Oct 2026', 5000,
                'Example School', api_config,
            )

        self.assertEqual(result, (True, 'wamid.test', None))
        args, kwargs = post.call_args
        self.assertEqual(args[0], 'https://graph.facebook.com/v22.0/123456789/messages')
        self.assertEqual(kwargs['headers']['Authorization'], 'Bearer private-test-token')
        self.assertEqual(
            [item['text'] for item in kwargs['json']['template']['components'][0]['parameters']],
            ['Ali Ahmad', 'Oct 2026', '5000', 'Example School'],
        )


if __name__ == '__main__':
    unittest.main()
