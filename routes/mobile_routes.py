"""Native mobile API over the website's existing school workflows.

No client-supplied endpoint names or SQL are executed. Each operation below is
explicitly allowlisted, retains its original decorator and business validation,
and runs in the current authenticated school context. No parallel ERP ledger.
"""
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal, InvalidOperation

from flask import Blueprint, abort, current_app, g, jsonify, request, session, send_file
from werkzeug.datastructures import ImmutableMultiDict
from werkzeug.exceptions import HTTPException

from database.connection import query
from routes.role_access import get_user_roles
from routes.auth_routes import log_activity
from security.csrf import get_csrf_token
from security.mobile_payload import mobile_form
from utils.mobile_responses import public_data

mobile_bp = Blueprint('mobile', __name__, url_prefix='/api/mobile/v1')
ALL = ('IT_Admin', 'Principal', 'FA', 'Finance', 'Teacher', 'Student')
STAFF = ('IT_Admin', 'Principal', 'FA')


def fields(*specs):
    """Small declarative native form schema; values still validated by handlers."""
    result = []
    for spec in specs:
        parts = spec.split(':', 2)
        name = parts[0]
        kind = parts[1] if len(parts) > 1 else 'text'
        item = {'name': name.rstrip('?'), 'label': name.rstrip('?').replace('_', ' ').title(),
                'type': kind, 'required': not name.endswith('?')}
        if len(parts) == 3:
            item['options'] = parts[2].split('|')
        result.append(item)
    return result


@dataclass
class Operation:
    title: str
    endpoint: str
    roles: tuple = ALL
    params: tuple = ()
    form: list = field(default_factory=list)
    defaults: dict = field(default_factory=dict)


@dataclass
class Module:
    title: str
    endpoint: str
    roles: tuple = ALL
    params: tuple = ()
    actions: dict = field(default_factory=dict)
    filters: list = field(default_factory=list)
    hidden: bool = False


def op(title, endpoint, roles=ALL, params=(), specs=(), defaults=None):
    return Operation(title, endpoint, roles, params, fields(*specs), defaults or {})


MODULES = {
    'admin-dashboard': Module('Dashboard', 'admin.dashboard', ('IT_Admin',)),
    'principal-dashboard': Module('Dashboard', 'principal.dashboard', ('Principal',)),
    'fa-dashboard': Module('Dashboard', 'fa.dashboard', ('FA',)),
    'finance-dashboard': Module('Dashboard', 'finance.dashboard', ('Finance',)),
    'teacher-dashboard': Module('Dashboard', 'teacher.dashboard', ('Teacher',)),
    'student-dashboard': Module('Dashboard', 'student.dashboard', ('Student',)),
    'accounts': Module('Schools users & enrollment', 'admin.users', ('IT_Admin',), actions={
        'create': op('Create account / enroll approved applicant', 'admin.create_user', ('IT_Admin',), specs=(
            'username', 'password:password', 'name', 'user_type:select:IT_Admin|Principal|FA|Finance|Teacher|Student',
            'email?', 'phone?', 'section_id?:number', 'roll_number?', 'subject?', 'qualification?',
            'academic_stream?', 'admission_application_id?:number')),
        'roles': op('Assign roles', 'admin.update_user_roles', ('IT_Admin',), ('user_id',),
                    ('roles:multi:IT_Admin|Principal|FA|Finance|Teacher|Student',)),
        'edit': op('Edit account', 'admin.edit_user', ('IT_Admin',), ('user_id',),
                   ('username', 'name', 'email?', 'phone?')),
        'reset': op('Reset account password', 'admin.reset_password', ('IT_Admin',), ('user_id',),
                    ('new_password:password', 'confirm_password:password')),
        'toggle': op('Toggle active status', 'admin.toggle_user', ('IT_Admin',), ('user_id',)),
        'activate': op('Activate student', 'admin.activate_student', ('IT_Admin',), ('student_id',)),
    }),
    'grades': Module('Grades & sections', 'admin.grades_sections', ('IT_Admin',), actions={
        'grade': op('Create grade', 'admin.create_grade', ('IT_Admin',), specs=('name',)),
        'section': op('Create section', 'admin.create_section', ('IT_Admin',), specs=('grade_id:number', 'name', 'capacity:number')),
    }),
    'subjects': Module('Subjects', 'admin.subjects', ('IT_Admin',), actions={
        'create': op('Create subject', 'admin.create_subject', ('IT_Admin',), specs=(
            'subject_name', 'grade_id:number', 'type:select:Theory|Lab', 'description?:multiline')),
    }),
    'audit': Module('Audit log', 'admin.audit_log', ('IT_Admin',)),
    'leave-policy': Module('Leave policy', 'admin.leave_management', ('IT_Admin',), actions={
        'save': op('Save school leave policy', 'admin.leave_management', ('IT_Admin',), specs=(
            'student_fa_threshold_days:number', 'permanent_teacher_annual_days:number', 'contract_teacher_annual_days:number')),
    }),
    'override': Module('Attendance overrides', 'admin.override_attendance', ('IT_Admin',), actions={
        'save': op('Save attendance corrections', 'admin.override_attendance', ('IT_Admin',), specs=(
            'section_id:number', 'subject_id:number', 'date:date', 'reason:multiline'), defaults={'save_override': '1'}),
    },
                       filters=fields('section_id?:number', 'subject_id?:number', 'date?:date')),
    'students': Module('Student records', 'fa.students', ('FA',), filters=fields('grade_id?:number', 'section_id?:number')),
    'reports': Module('Academic reports', 'fa.reports', ('FA',)),
    'teacher-attendance': Module('Teacher attendance', 'fa.teacher_attendance', ('FA',), actions={
        'save': op('Save register', 'fa.teacher_attendance', ('FA',), defaults={'action': 'save_attendance'}),
    }),
    'course-assignment': Module('Course assignments', 'fa.assign_courses', ('FA',), actions={
        'assign': op('Assign teacher to sections', 'fa.assign_courses', ('FA',), specs=(
            'teacher_id:number', 'subject_id:number', 'section_ids:ids', 'periods_per_week:number')),
        'load': op('Set course load', 'fa.assign_courses', ('FA',), specs=(
            'assignment_id:number', 'periods_per_week:number'), defaults={'action': 'set_load'}),
        'remove': op('Remove course assignment', 'fa.remove_assignment', ('FA',), ('assignment_id',)),
    }),
    'availability': Module('Teacher availability', 'fa.teacher_availability', ('FA',)),
    'my-availability': Module('My availability', 'teacher.availability', ('Teacher',), actions={
        'save': op('Submit available slots', 'teacher.availability', ('Teacher',), specs=('available_slots?:ids',)),
    }),
    'availability-review': Module('Review teacher availability', 'fa.review_teacher_availability', ('FA',), ('teacher_id',), actions={
        'save': op('Save reviewed availability', 'fa.review_teacher_availability', ('FA',), ('teacher_id',), ('available_slots?:ids',)),
    }, hidden=True),
    'teacher-profile': Module('Teacher academic profile', 'fa.teacher_profile', ('FA',), ('teacher_id',), hidden=True),
    'timetable': Module('Timetable', 'fa.timetable', ('FA',), actions={
        'setup': op('Configure school periods', 'fa.timetable', ('FA',), specs=(
            'school_days:multi:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday', 'period_count:number',
            'school_start_time:time', 'period_duration_minutes:number', 'break_name?', 'break_after_period?:number',
            'break_duration_minutes?:number'), defaults={'action': 'save_schedule'}),
        'generate': op('Generate timetable draft', 'fa.timetable', ('FA',), defaults={'action': 'generate'}),
        'publish': op('Publish draft', 'fa.timetable', ('FA',), specs=('draft_id:number',), defaults={'action': 'publish'}),
        'add': op('Add timetable slot', 'fa.timetable', ('FA',), specs=(
            'section_id:number', 'subject_id:number', 'teacher_id:number', 'day:select:Monday|Tuesday|Wednesday|Thursday|Friday|Saturday',
            'period:number', 'start_time:time', 'end_time:time', 'room_type:select:Classroom|Lab'), defaults={'action': 'add'}),
        'delete': op('Delete slot', 'fa.timetable', ('FA',), specs=('slot_id:number',), defaults={'action': 'delete'}),
    }, filters=fields('section_id?:number')),
    'exams': Module('Exam scheduling', 'fa.exam_schedule', ('FA',), actions={
        'create': op('Schedule examination', 'fa.exam_schedule', ('FA',), specs=(
            'subject_id:number', 'grade_id:number', 'exam_type:select:Quiz|Mid-Term|Final-Term|Assignment',
            'exam_date:date', 'start_time:time', 'end_time:time', 'room?')),
    }),
    'fa-leaves': Module('Student leave approvals', 'fa.leave_requests', ('FA',), actions={
        'review': op('Review leave', 'fa.respond_leave_request', ('FA',), specs=(
            'leave_id:number', 'action:select:approve|reject', 'response_note?:multiline')),
    }),
    'principal-leaves': Module('Student leave approvals', 'principal.leave_requests', ('Principal',), actions={
        'review': op('Review leave', 'principal.respond_leave_request', ('Principal',), specs=(
            'leave_id:number', 'action:select:approve|reject', 'response_note?:multiline')),
    }),
    'fees': Module('Student fees', 'finance.fees', ('Finance',), actions={
        'paid': op('Record paid month', 'finance.mark_fee_paid', ('Finance',), specs=('student_id:number', 'month_year:month')),
        'structure': op('Set grade fee structure', 'finance.set_fee_structure', ('Finance',), specs=('grade_id:number', 'amount:number')),
    }, filters=fields('month?:month', 'grade_id?:number', 'section_id?:number')),
    'payroll': Module('Payroll & salary slips', 'finance.payroll', ('Finance',), actions={
        'run': op('Calculate payroll', 'finance.run_payroll', ('Finance',), specs=('month_year:month',)),
        'settings': op('Teacher payroll settings', 'finance.save_payroll_settings', ('Finance',), ('teacher_id',), (
            'employment_type:select:Permanent|Contract', 'monthly_salary:number', 'annual_leave_days:number',
            'working_days_per_month:number', 'deduction_basis:select:PerDay|PerHalfDay|PerClass')),
    }, filters=fields('month?:month')),
    'teacher-leaves-finance': Module('Teacher leave review', 'finance.teacher_leave_requests', ('Finance',), actions={
        'review': op('Review teacher leave', 'finance.review_teacher_leave', ('Finance',), ('leave_id',),
                     ('action:select:approve|reject', 'review_note?:multiline')),
    }),
    'my-salary': Module('My salary', 'teacher.my_salary', ('Teacher',)),
    'teacher-timetable': Module('My weekly timetable', 'mobile.teacher_timetable', ('Teacher',)),
    'teacher-homework': Module('Homework & student work', 'mobile.teacher_homework', ('Teacher',), actions={
        'create': op('Assign homework', 'mobile.teacher_homework', ('Teacher',), specs=(
            'subject_id:number', 'section_id:number', 'title', 'instructions:multiline', 'due_date:date', 'total_marks:number')),
        'grade': op('Grade homework submission', 'mobile.grade_homework', ('Teacher',), ('submission_id',), ('marks:number',)),
    }),
    'teacher-attendance-students': Module('Class attendance', 'teacher.attendance', ('Teacher',),
                                        filters=fields('date?:date', 'subject_id?:number', 'section_id?:number')),
    'grading': Module('Pending grading', 'teacher.pending_grading', ('Teacher',)),
    'teacher-student-leaves': Module('Approved student leave', 'teacher.leave_requests', ('Teacher',)),
    'my-leave': Module('My leave requests', 'teacher.my_leave', ('Teacher',), actions={
        'create': op('Request leave', 'teacher.my_leave', ('Teacher',), specs=(
            'leave_date:date', 'leave_type:select:FullDay|HalfDay', 'reason:multiline')),
    }),
    'my-attendance': Module('My attendance', 'student.attendance', ('Student',), filters=fields('subject_id?:number')),
    'my-courses': Module('My courses', 'student.courses', ('Student',)),
    'my-assignments': Module('Assignments', 'student.assignments', ('Student',), actions={
        'submit': op('Submit assignment', 'student.submit_assignment', ('Student',), ('assignment_id',),
                     ('text_response?:multiline', 'file?:file')),
    }),
    'homework': Module('Homework', 'student.homework', ('Student',), actions={
        'submit': op('Submit homework', 'student.submit_homework', ('Student',), ('homework_id',),
                     ('text_response?:multiline', 'file?:file')),
    }),
    'my-results': Module('Results', 'student.results', ('Student',)),
    'my-exams': Module('Exam schedule', 'student.exam_schedule', ('Student',)),
    'my-timetable': Module('My timetable', 'student.timetable', ('Student',)),
    'my-fees': Module('My fees', 'student.fees', ('Student',)),
    'my-records': Module('Previous academic records', 'student.previous_records', ('Student',)),
    'my-id': Module('Student profile & ID', 'student.id_card', ('Student',)),
    'student-leave': Module('My leave requests', 'student.leave', ('Student',), actions={
        'create': op('Request leave', 'student.leave', ('Student',), specs=(
            'from_date:date', 'to_date:date', 'reason:multiline', 'attachment?:file')),
    }),
    'notices': Module('Notices', 'notices.index', actions={
        'create': op('Publish notice', 'notices.create', STAFF, specs=(
            'title', 'content:multiline', 'category:select:General|Academic|Holiday|Event|Exam|Urgent',
            'priority:select:Normal|High|Urgent', 'target_role:select:All|Student|Teacher|FA|Finance|Principal|IT_Admin',
            'grade_id?:number', 'section_id?:number')),
        'toggle': op('Toggle notice', 'notices.toggle', STAFF, ('notice_id',)),
        'delete': op('Delete notice', 'notices.delete', STAFF, ('notice_id',)),
    }, filters=fields('search?')),
    'calendar': Module('School calendar', 'calendar.index', actions={
        'create': op('Create event', 'calendar.create', STAFF, specs=(
            'title', 'description?:multiline', 'start_date:date', 'end_date?:date',
            'event_type:select:Holiday|Exam|Sports|Meeting|Academic|Celebration', 'target_audience:select:All|Student|Teacher|Staff')),
        'delete': op('Delete event', 'calendar.delete', STAFF, ('event_id',)),
    }, filters=fields('year?:number', 'month?:number')),
    'library': Module('Library catalog', 'library.catalog', actions={
        'add': op('Add book', 'library.add_book', STAFF, specs=(
            'title', 'author', 'isbn?', 'category?', 'rack_location?', 'total_copies:number')),
        'issue': op('Issue book', 'library.issue_book', STAFF, specs=(
            'book_id:number', 'recipient_type:select:Student|Teacher', 'student_id?:number',
            'teacher_id?:number', 'due_date:date', 'notes?')),
    }, filters=fields('q?', 'category?')),
    'circulation': Module('Library circulation', 'library.circulation', STAFF, actions={
        'return': op('Return book', 'library.return_book', STAFF, ('issue_id',), ('fine_amount?:number',)),
    }, filters=fields('status?:select:Issued|Returned|Lost|All')),
    'my-books': Module('My library loans', 'library.my_books', ('Student',)),
    'admissions': Module('Admissions', 'admission.gr_admissions', ('IT_Admin',), actions={
        'intake': op('Set admission intake', 'admission.toggle_intake', ('IT_Admin',), specs=('action:select:open|close',)),
    }),
    'documents': Module('Student documents', 'documents.index', ('IT_Admin', 'Principal'), filters=fields('search?', 'page?:number')),
    'analytics': Module('Academic analytics', 'documents.academic_analytics', ('Principal', 'Teacher'), filters=fields('grade_id?:number', 'section_id?:number', 'subject_id?:number', 'exam_type?')),
    'defaulters': Module('Fee defaulters & parent communications', 'documents.defaulters', ('IT_Admin', 'Finance', 'Principal', 'FA'), actions={
        'consent': op('Record parent WhatsApp consent', 'documents.update_whatsapp_consent', (*STAFF, 'Finance'), ('student_id',), (
            'consent_status:select:OptedIn|OptedOut', 'consent_source?', 'confirm_consent:select:yes|no')),
        'remind': op('Send consented fee reminders', 'documents.send_fee_reminders', (*STAFF, 'Finance'), specs=(
            'month:month', 'student_ids:ids', 'confirm_send:select:yes|no')),
    },
                         filters=fields('month?:month', 'grade_id?:number', 'section_id?:number')),
    'parents': Module('Parent communications', 'documents.parent_communication', ('IT_Admin', 'Principal', 'Teacher'), filters=fields('grade_id?:number', 'section_id?:number', 'q?')),
    'board': Module('Board marksheets', 'documents.board_marksheets', STAFF, actions={
        'create': op('Receive board document batch', 'documents.board_marksheets', STAFF, specs=(
            'board_name', 'academic_session', 'class_level:select:9|10|11|12', 'batch_reference?',
            'received_date:date', 'total_marksheets:number', 'notes?:multiline',
            'document_type:select:Roll Slip|DMC|Pass Certificate / Sanad|Character Certificate|Migration Certificate|Other', 'storage_location?')),
    }),
    'notifications': Module('Notifications', 'get_notifications', actions={
        'read': op('Mark notification read', 'mark_notification_read', params=('notif_id',)),
        'read-all': op('Mark all read', 'mark_all_read'),
    }),
    # Detail modules are reached from a native record action, not empty cards.
    'teacher-course': Module('Course workspace', 'teacher.course', ('Teacher',), ('subject_id', 'section_id'), actions={
        'assignment': op('Create assignment', 'teacher.create_assignment', ('Teacher',), ('subject_id', 'section_id'),
                         ('title', 'instructions:multiline', 'due_date:date', 'total_marks:number')),
        'material': op('Upload course material', 'teacher.upload_material', ('Teacher',), ('subject_id', 'section_id'),
                       ('title', 'description?:multiline', 'material_type:select:PDF|Notes|Slides|Video|Link', 'file?:file', 'external_url?')),
        'attendance': op('Save class attendance', 'teacher.save_attendance', ('Teacher',), ('subject_id', 'section_id'), ('date:date',)),
        'marks': op('Save exam marks', 'teacher.save_results', ('Teacher',), ('subject_id', 'section_id'),
                    ('exam_type:select:Quiz|Mid-Term|Final-Term|Assignment', 'exam_date:date', 'total_marks:number')),
    }, hidden=True),
    'student-course': Module('Course materials', 'student.course_detail', ('Student',), ('subject_id',), hidden=True),
    'submissions': Module('Student submissions', 'teacher.submissions', ('Teacher',), ('assignment_id',), actions={
        'grade': op('Grade submission', 'teacher.grade_submission', ('Teacher',), specs=(
            'submission_id:number', 'marks:number', 'feedback?:multiline')),
    }, hidden=True),
    'admission': Module('Admission review', 'admission.application_detail', ('IT_Admin',), ('application_id',), actions={
        'review': op('Review application', 'admission.review_application', ('IT_Admin',), ('application_id',),
                     ('action:select:request_corrections|send_to_admin|reject', 'note?:multiline')),
        'document': op('Review document', 'admission.review_admission_document', ('IT_Admin',), ('application_id', 'document_id'),
                       ('decision:select:approve|reject|replace', 'remarks?:multiline')),
    }, hidden=True),
    'student-document': Module('Academic documents & certificates', 'documents.student_profile', ('IT_Admin', 'Principal'), ('student_id',), actions={
        'record': op('Add previous record', 'documents.student_profile', ('IT_Admin', 'Principal'), ('student_id',), (
            'previous_school', 'previous_grade?', 'academic_year?', 'record_type', 'title', 'details?:multiline',
            'record_date?:date', 'marks_obtained?:number', 'total_marks?:number', 'file?:file')),
        'certificate': op('Issue certificate', 'documents.certificate', ('IT_Admin', 'Principal'), ('student_id',), (
            'type:select:Bonafide|Character|Transfer|Leaving|Suspension|Admission|Pass', 'reason?:multiline',
            'effective_date?:date', 'academic_session?', 'result_details?', 'verified_result?:select:yes|no')),
    }, hidden=True),
    'verification': Module('Verify student documents', 'gr.verify', ('IT_Admin',), ('student_id',), actions={
        'upload': op('Upload student document', 'gr.verify', ('IT_Admin',), ('student_id',), (
            'document_type:select:Birth Certificate|Previous School Record|ID Proof|Address Proof|Other', 'document:file', 'remarks?'), {'action': 'upload_doc'}),
        'verify': op('Verify document', 'gr.verify', ('IT_Admin',), ('student_id',), ('doc_id:number',), {'action': 'verify_doc'}),
        'complete': op('Complete student verification', 'gr.verify', ('IT_Admin',), ('student_id',), defaults={'action': 'verify_student'}),
    }, hidden=True),
    'board-batch': Module('Board batch & distribution', 'documents.board_marksheet_batch', STAFF, ('batch_id',), actions={
        'collect': op('Record board document handover', 'documents.record_marksheet_collection', STAFF, ('batch_id',), (
            'student_id:number', 'recipient_type:select:Student|Guardian|Authorized Proxy|Self-Signed / Admin Verified',
            'recipient_name', 'recipient_cnic?', 'recipient_contact?', 'clerk_verified:select:yes|no', 'signature_file?:file')),
    }, filters=fields('search?', 'student_page?:number', 'receipt_page?:number'), hidden=True),
    'board-results': Module('Board results', 'documents.board_results', STAFF, ('batch_id',), actions={
        'publish': op('Publish checked board results', 'documents.publish_board_results', STAFF, ('batch_id',)),
    }, hidden=True),
    'board-student': Module('Student board results', 'documents.board_result_student', STAFF, ('batch_id', 'student_id'), actions={
        'save': op('Save verified subject marks', 'documents.board_result_student', STAFF, ('batch_id', 'student_id'), (
            'external_roll_number', 'subject_name:ids', 'marks_obtained:ids', 'total_marks:ids',
            'theory_marks?:ids', 'practical_marks?:ids', 'board_grade_gpa?:ids')),
    }, hidden=True),
    'conduct': Module('Student conduct', 'documents.student_conduct', (*STAFF, 'Teacher', 'Student'), ('student_id',), actions={
        'record': op('Record conduct / commendation', 'documents.add_student_conduct', (*STAFF, 'Teacher'), ('student_id',), (
            'title', 'description:multiline', 'log_type:select:Commendation|Achievement|Discipline_Warning|Attendance_Notice', 'incident_date:date')),
    }, hidden=True),
    'board-import': Module('Board CSV import', 'documents.board_results_import', STAFF, ('batch_id',), actions={
        'preview': op('Preview CSV import', 'documents.board_results_import', STAFF, ('batch_id',), ('csv_file:file',), {'action': 'preview'}),
        'commit': op('Commit validated import preview', 'documents.board_results_import', STAFF, ('batch_id',), defaults={'action': 'commit'}),
    }, hidden=True),
    'report-card': Module('Report card', 'documents.report_card', ('IT_Admin', 'Principal', 'Student'), ('student_id',), hidden=True),
    'challan': Module('Fee challan', 'documents.fee_challan', ('IT_Admin', 'Finance', 'Principal', 'Student'), ('student_id',), hidden=True),
    'salary-slip': Module('Salary slip', 'finance.salary_slip', ('Finance',), ('teacher_id', 'month_year'), hidden=True),
    'my-salary-slip': Module('Salary slip', 'teacher.my_salary_slip', ('Teacher',), ('month_year',), hidden=True),
    'platform-schools': Module('Schools & administrators', 'admin.schools', ('Platform',), actions={
        'create': op('Provision school', 'admin.create_school_route', ('Platform',), specs=(
            'name', 'code', 'admin_name', 'admin_username', 'admin_password:password',
            'admin_email?', 'address?', 'subscription_expires_on:date')),
        'extend': op('Extend school access', 'admin.extend_school_access', ('Platform',), ('school_id',), ('extension_days:number',)),
        'toggle': op('Toggle school status', 'admin.toggle_school_route', ('Platform',), ('school_id',)),
        'switch': op('Open school workspace', 'admin.switch_school', ('Platform',), ('school_id',)),
    }),
    'platform-reports': Module('Platform reports', 'admin.platform_reports', ('Platform',)),
    'platform-activity': Module('Platform activity', 'admin.platform_activity', ('Platform',)),
}


@mobile_bp.before_request
def require_mobile_identity():
    if not session.get('user_id') or not session.get('school_id'):
        return jsonify({'error': 'Session expired. Please sign in.'}), 401
    identity = query(
        '''SELECT u.id, u.is_active, u.is_super_admin, s.status AS school_status
           FROM users u LEFT JOIN schools s ON s.id=%s
           WHERE u.id=%s AND (u.school_id=%s OR u.is_super_admin=1)''',
        (session['school_id'], session['user_id'], session['school_id']), fetch_one=True)
    if not identity or not identity['is_active'] or (
            not identity['is_super_admin'] and identity.get('school_status') != 'Active'):
        session.clear()
        return jsonify({'error': 'Account or school access is inactive.'}), 401
    session['is_super_admin'] = bool(identity['is_super_admin'])
    if not identity['is_super_admin']:
        session['platform_mode'] = False
    roles = get_user_roles(session['user_id'], session['school_id'],
                           default_role=session.get('user_type'), query_fn=query)
    if not identity['is_super_admin'] and session.get('user_type') not in roles:
        session.clear()
        return jsonify({'error': 'Role access has been revoked. Please sign in.'}), 401
    if not identity['is_super_admin']:
        session['available_roles'] = roles
    g.mobile_api = True


@mobile_bp.after_request
def secure_response(response):
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-CSRFToken'] = get_csrf_token()
    response.headers['X-Content-Type-Options'] = 'nosniff'
    return response


@mobile_bp.errorhandler(HTTPException)
def json_error(error):
    return jsonify({'error': {
        400: 'Check the submitted fields.', 403: 'This operation is not permitted.',
        404: 'Record not found in your school.', 413: 'File is too large.',
    }.get(error.code, 'The request could not be completed.')}), error.code


def _allowed(roles):
    if 'Platform' in roles:
        return bool(session.get('is_super_admin') and session.get('platform_mode', True))
    return session.get('user_type') in roles and not (
        session.get('is_super_admin') and session.get('platform_mode', True))


def _params(names):
    source = request.form if request.method == 'POST' else request.args
    result = {}
    for name in names:
        raw = source.get(name, '')
        if name.endswith('_id'):
            try:
                value = int(raw)
                if value < 1:
                    raise ValueError()
            except (ValueError, TypeError):
                abort(400)
        else:
            value = str(raw)
            if not value or len(value) > 50:
                abort(400)
        result[name] = value
    return result


def _invoke(endpoint, params):
    # Call the decorated original handler. Never unwrap authorization.
    session.pop('_flashes', None)
    response = current_app.make_response(current_app.view_functions[endpoint](**params))
    messages = session.pop('_flashes', [])
    failures = [str(message) for category, message in messages if category in ('danger', 'error', 'warning')]
    if failures and response.status_code < 400:
        return jsonify({'success': False, 'error': '\n'.join(failures)}), 409
    if 300 <= response.status_code < 400:
        failed = request.method == 'GET' or any(c in ('danger', 'error', 'warning') for c, _ in messages)
        if not messages:
            failed = True
        return jsonify({'success': not failed,
                        'error' if failed else 'message': '\n'.join(str(m) for _, m in messages)
                        or 'The operation is unavailable for this account or record.'}), 409 if failed else 200
    if response.is_json:
        data = response.get_json()
        if isinstance(data, list):
            data = {'success': True, 'data': {'records': data}}
        if isinstance(data, dict):
            data = public_data(data)
            if response.status_code >= 400 and not data.get('error'):
                data.update(success=False, error='\n'.join(failures) or 'Check the submitted fields.')
            if messages:
                data['messages'] = [str(m) for _, m in messages]
            return jsonify(data), response.status_code
    return response


@mobile_bp.route('/modules')
def modules():
    return jsonify({'modules': [
        {'id': key, 'title': module.title} for key, module in MODULES.items()
        if not module.hidden and _allowed(module.roles)
    ], 'user': {key: session.get(key) for key in (
        'user_id', 'username', 'user_type', 'school_id', 'school_code', 'school_name',
        'available_roles', 'is_super_admin', 'platform_mode')}, 'version': 1})


@mobile_bp.route('/platform', methods=['POST'])
def platform_workspace():
    if not session.get('is_super_admin'):
        abort(403)
    session['user_type'] = 'IT_Admin'
    session['platform_mode'] = True
    return jsonify({'success': True})


@mobile_bp.route('/modules/<key>')
def read_module(key):
    module = MODULES.get(key)
    if not module:
        abort(404)
    if not _allowed(module.roles):
        abort(403)
    response = current_app.make_response(_invoke(module.endpoint, _params(module.params)))
    if response.is_json and response.status_code == 200:
        payload = response.get_json()
        payload['title'] = module.title
        payload['filters'] = module.filters
        payload['actions'] = [
            {'id': name, 'title': action.title, 'fields':
             fields(*(p + (':number' if p.endswith('_id') else '') for p in action.params if p not in module.params)) + action.form}
            for name, action in module.actions.items() if _allowed(action.roles)
        ]
        return jsonify(payload)
    return response


@mobile_bp.route('/modules/<key>/actions/<action_name>', methods=['POST'])
def mutate_module(key, action_name):
    module = MODULES.get(key)
    action = module.actions.get(action_name) if module else None
    if not module or not action:
        abort(404)
    if not _allowed(module.roles) or not _allowed(action.roles):
        abort(403)
    request.form = mobile_form()
    request.form = ImmutableMultiDict([
        *((k, v) for k, v in request.form.items(multi=True) if k not in action.defaults),
        *action.defaults.items()])
    if action.endpoint == 'teacher.create_assignment' and not request.form.getlist('section_ids'):
        request.form = ImmutableMultiDict([*request.form.items(multi=True), ('section_ids', request.form.get('section_id', ''))])
    if action.endpoint == 'documents.certificate':
        request.args = ImmutableMultiDict([('type', request.form.get('type', 'Bonafide'))])
    for spec in action.form:
        if spec['type'] == 'file':
            upload = request.files.get(spec['name'])
            if spec['required'] and (not upload or not upload.filename):
                return jsonify({'error': f"{spec['label']} is required."}), 400
            continue
        value = request.form.get(spec['name'], '')
        if spec['required'] and not value:
            return jsonify({'error': f"{spec['label']} is required."}), 400
        if value and spec.get('options') and spec['type'] == 'select' and value not in spec['options']:
            abort(400)
        if len(value) > 16000:
            abort(400)
    for name, value in request.form.items():
        if name.startswith('status_') and value not in {'Present', 'Absent', 'Late', 'Leave'}:
            abort(400)
    return _invoke(action.endpoint, _params(action.params))


FILES = {
    'teacher-material': ('teacher.material_file', ('material_id',), ('Teacher', 'Student')),
    'teacher-submission': ('teacher.submission_file', ('submission_id',), ('Teacher',)),
    'student-submission': ('student.submission_file', ('submission_id',), ('Student',)),
    'admission-document': ('admission.admission_document', ('document_id',), ('IT_Admin',)),
    'student-document': ('gr.document_file', ('doc_id',), ('IT_Admin',)),
    'previous-record': ('documents.previous_record_file', ('student_id', 'record_id'), ALL),
    'leave-attachment': ('student.leave_attachment', ('leave_id',), ALL),
    'results-export': ('export_results_csv', ('student_id',), ('Student',)),
    'homework-submission': ('mobile.homework_file', ('submission_id',), ('Teacher', 'Student')),
}


@mobile_bp.route('/files/<kind>')
def download_file(kind):
    spec = FILES.get(kind)
    if not spec:
        abort(404)
    endpoint, params, roles = spec
    if not _allowed(roles):
        abort(403)
    return _invoke(endpoint, _params(params))


@mobile_bp.route('/academic/teacher-timetable')
def teacher_timetable():
    if not _allowed(('Teacher',)):
        abort(403)
    rows = query('''SELECT tt.*, sub.subject_name, sec.name AS section_name, g.name AS grade_name
                    FROM timetable tt JOIN teachers t ON t.id=tt.teacher_id
                    JOIN sections sec ON sec.id=tt.section_id JOIN grades g ON g.id=sec.grade_id
                    JOIN subjects sub ON sub.id=tt.subject_id AND sub.grade_id=g.id
                    WHERE t.user_id=%s AND t.school_id=%s AND g.school_id=t.school_id
                    ORDER BY FIELD(tt.day,'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'),tt.period''',
                 (session['user_id'], session['school_id']), fetch=True)
    return jsonify({'success': True, 'data': {'timetable': public_data(rows)}})


@mobile_bp.route('/academic/homework', methods=['GET', 'POST'])
def teacher_homework():
    """Backend extension for existing homework tables; no browser authoring route existed."""
    if not _allowed(('Teacher',)):
        abort(403)
    if request.method == 'POST':
        try:
            due = date.fromisoformat(request.form.get('due_date', ''))
            total = int(request.form.get('total_marks', ''))
            subject = int(request.form.get('subject_id', ''))
            section = int(request.form.get('section_id', ''))
        except (ValueError, TypeError):
            abort(400)
        title = request.form.get('title', '').strip()
        instructions = request.form.get('instructions', '').strip()
        if not title or len(title) > 200 or not instructions or not 1 <= total <= 999:
            abort(400)
        assignment = query('''SELECT st.teacher_id FROM subject_teachers st
                              JOIN teachers t ON t.id=st.teacher_id
                              JOIN sections sec ON sec.id=st.section_id
                              JOIN grades g ON g.id=sec.grade_id AND g.school_id=t.school_id
                              JOIN subjects sub ON sub.id=st.subject_id AND sub.grade_id=g.id
                              WHERE t.user_id=%s AND t.school_id=%s AND st.subject_id=%s AND st.section_id=%s''',
                           (session['user_id'], session['school_id'], subject, section), fetch_one=True)
        if not assignment:
            abort(404)
        record = query('''INSERT INTO homework (teacher_id,subject_id,section_id,title,instructions,due_date,total_marks)
                          VALUES (%s,%s,%s,%s,%s,%s,%s)''',
                       (assignment['teacher_id'], subject, section, title, instructions, due, total))
        log_activity(session['user_id'], 'CREATE_HOMEWORK', f'Created homework {record}')
        return jsonify({'success': True, 'message': 'Homework assigned to your course.', 'homework_id': record})
    courses = query('''SELECT st.subject_id,st.section_id,sub.subject_name,sec.name AS section_name,g.name AS grade_name
                       FROM subject_teachers st JOIN teachers t ON t.id=st.teacher_id
                       JOIN sections sec ON sec.id=st.section_id JOIN grades g ON g.id=sec.grade_id AND g.school_id=t.school_id
                       JOIN subjects sub ON sub.id=st.subject_id AND sub.grade_id=g.id
                       WHERE t.user_id=%s AND t.school_id=%s''',
                    (session['user_id'], session['school_id']), fetch=True)
    work = query('''SELECT h.*, sub.subject_name, sec.name AS section_name FROM homework h
                    JOIN teachers t ON t.id=h.teacher_id JOIN sections sec ON sec.id=h.section_id
                    JOIN grades g ON g.id=sec.grade_id AND g.school_id=t.school_id
                    JOIN subjects sub ON sub.id=h.subject_id AND sub.grade_id=g.id
                    WHERE t.user_id=%s AND t.school_id=%s ORDER BY h.due_date DESC''',
                 (session['user_id'], session['school_id']), fetch=True)
    submissions = _homework_submissions()
    return jsonify({'success': True, 'data': public_data({'courses': courses, 'homework': work, 'homework_submissions': submissions})})


def _homework_submissions(submission_id=None):
    clauses = ['stu.school_id=%s', 't.school_id=stu.school_id', 'g.school_id=stu.school_id']
    params = [session['school_id']]
    if session.get('user_type') == 'Teacher':
        clauses.append('t.user_id=%s')
    elif session.get('user_type') == 'Student':
        clauses.append('stu.user_id=%s')
    else:
        abort(403)
    params.append(session['user_id'])
    if submission_id is not None:
        clauses.append('hs.id=%s')
        params.append(submission_id)
    return query('''SELECT hs.*, h.title, h.total_marks, stu.name AS student_name, stu.roll_number
                    FROM homework_submissions hs JOIN homework h ON h.id=hs.homework_id
                    JOIN teachers t ON t.id=h.teacher_id
                    JOIN students stu ON stu.id=hs.student_id AND stu.section_id=h.section_id
                    JOIN sections sec ON sec.id=h.section_id JOIN grades g ON g.id=sec.grade_id
                    JOIN subjects sub ON sub.id=h.subject_id AND sub.grade_id=g.id
                    WHERE ''' + ' AND '.join(clauses) + ' ORDER BY hs.submitted_at DESC', tuple(params), fetch=True) or []


@mobile_bp.route('/academic/homework/<int:submission_id>/grade', methods=['POST'])
def grade_homework(submission_id):
    if not _allowed(('Teacher',)):
        abort(403)
    submissions = _homework_submissions(submission_id)
    if not submissions:
        abort(404)
    try:
        marks = Decimal(request.form.get('marks', ''))
        if not marks.is_finite() or not 0 <= marks <= submissions[0]['total_marks']:
            raise ValueError()
    except (InvalidOperation, ValueError, TypeError):
        abort(400)
    query('UPDATE homework_submissions SET marks_obtained=%s,graded_by=%s,graded_at=NOW() WHERE id=%s',
          (marks, session['user_id'], submission_id))
    log_activity(session['user_id'], 'GRADE_HOMEWORK', f'Graded homework submission {submission_id}')
    return jsonify({'success': True, 'message': 'Homework grade saved.'})


@mobile_bp.route('/academic/homework/<int:submission_id>/file')
def homework_file(submission_id):
    submissions = _homework_submissions(submission_id)
    if not submissions:
        abort(404)
    from routes.student_routes import _student_submission_upload_path
    path = _student_submission_upload_path(submissions[0].get('file_path'))
    if not path:
        abort(404)
    return send_file(path, as_attachment=True, download_name=path.name)
