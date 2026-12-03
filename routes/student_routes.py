from flask import Blueprint, request, redirect, url_for, flash, session, jsonify, current_app, abort, send_file
from utils.mobile_responses import render_template
from datetime import date
from database.connection import query, format_time
from routes.auth_routes import login_required, log_activity
import os
from pathlib import Path
from config import Config
from security.file_uploads import UploadValidationError, save_validated_upload
from routes.leave_workflow import (
    load_school_leave_policy,
    notify_school_role,
    teacher_is_first_period_for_leave,
)
from routes.timetable_scheduler import DAYS, MAX_PERIODS, load_school_grid
from routes.academic_helpers import grade_level_from_name


def month_list():
    months = []
    current = date.today().replace(day=1)
    for _ in range(12):
        months.append(current.strftime('%b %Y'))
        if current.month == 12:
            current = current.replace(year=current.year + 1, month=1)
        else:
            current = current.replace(month=current.month + 1)
    return months

student_bp = Blueprint('student', __name__, url_prefix='/student')

def get_student_record():
    """Get student record for current user."""
    school_id = session.get('school_id')
    if school_id is None:
        return None
    return query(
        """SELECT s.*, sec.name as section_name, g.name as grade_name, g.id as grade_id
           FROM students s
           JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id AND g.school_id = s.school_id
           WHERE s.user_id = %s AND s.school_id = %s AND u.school_id = %s""",
        (session['user_id'], school_id, school_id),
        fetch_one=True
    )


def _student_submission_upload_path(file_path):
    if not file_path:
        return None

    if file_path.startswith('private/submissions/'):
        filename = file_path.removeprefix('private/submissions/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        root = Path(current_app.config.get(
            'PRIVATE_SUBMISSIONS_FOLDER',
            os.path.join(current_app.instance_path, 'submissions')
        )).resolve()
    elif file_path.startswith('uploads/submissions/'):
        filename = file_path.removeprefix('uploads/submissions/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        root = (Path(current_app.static_folder) / 'uploads' / 'submissions').resolve()
    else:
        return None

    candidate = (root / filename).resolve()
    try:
        candidate.relative_to(root)
    except ValueError:
        return None
    return candidate if candidate.is_file() else None


def _student_material_upload_path(file_path):
    if not file_path:
        return None

    if file_path.startswith('private/course_materials/'):
        filename = file_path.removeprefix('private/course_materials/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        root = Path(current_app.config.get(
            'PRIVATE_MATERIALS_FOLDER',
            os.path.join(current_app.instance_path, 'course_materials')
        )).resolve()
    elif file_path.startswith('uploads/materials/'):
        filename = file_path.removeprefix('uploads/materials/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        root = (Path(current_app.static_folder) / 'uploads' / 'materials').resolve()
    else:
        return None

    candidate = (root / filename).resolve()
    try:
        candidate.relative_to(root)
    except ValueError:
        return None
    return candidate if candidate.is_file() else None


@student_bp.route('/dashboard')
@login_required(['Student'])
def dashboard():
    student = get_student_record()
    if not student:
        flash('Student profile not found.', 'danger')
        return redirect(url_for('auth.logout'))
    
    if student['status'] == 'PendingLogin':
        return render_template('student/pending.html', student=student)
    
    section_id = student['section_id']
    
    # Course list
    courses = []
    if section_id:
        courses = query(
                """SELECT st.*, s.subject_name, s.id as subject_id, s.type, t.name as teacher_name
               FROM subject_teachers st
               JOIN subjects s ON st.subject_id = s.id
               JOIN grades g ON g.id = s.grade_id AND g.school_id = %s
               JOIN sections sec ON sec.id = st.section_id AND sec.grade_id = g.id
               JOIN teachers t ON st.teacher_id = t.id AND t.school_id = g.school_id
               JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
               WHERE st.section_id = %s
                 AND u.school_id = %s
               ORDER BY s.subject_name""",
            (session['school_id'], section_id, session['school_id']),
            fetch=True
        )
    
    # Latest announcements
    announcements = query(
        """SELECT a.* FROM announcements a
           WHERE a.school_id = %s AND a.is_active = 1
           AND (a.target_role = 'All' OR a.target_role = 'Student')
           AND (a.grade_id IS NULL OR a.grade_id = %s)
           AND (a.section_id IS NULL OR a.section_id = %s)
           ORDER BY a.created_at DESC LIMIT 5""",
        (session['school_id'], student['grade_id'], section_id),
        fetch=True
    )
    
    return render_template(
        'student/dashboard.html',
        student=student,
        courses=courses,
        announcements=announcements,
        grade_level=grade_level_from_name(student.get('grade_name')),
    )

@student_bp.route('/attendance')
@login_required(['Student'])
def attendance():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))
    
    section_id = student['section_id']
    subject_id = request.args.get('subject_id', type=int)
    
    # Get all subjects for this section
    subjects = query(
        """SELECT s.*, st.teacher_id, t.name as teacher_name
           FROM subjects s
           JOIN subject_teachers st ON s.id = st.subject_id AND st.section_id = %s
           JOIN grades g ON g.id = s.grade_id AND g.school_id = %s
           JOIN sections sec ON sec.id = st.section_id AND sec.grade_id = g.id
           JOIN teachers t ON st.teacher_id = t.id AND t.school_id = g.school_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           ORDER BY s.subject_name""",
        (section_id, session['school_id']),
        fetch=True
    ) if section_id else []

    if subject_id and not any(int(subject['id']) == subject_id for subject in subjects):
        flash('That course is not assigned to your section.', 'danger')
        return redirect(url_for('student.attendance'))
    
    # Calculate attendance for each subject
    for sub in subjects:
        stats = query(
            """SELECT 
                  COUNT(*) as total,
                  SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present,
                  SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END) as absent,
                  SUM(CASE WHEN a.status = 'Late' THEN 1 ELSE 0 END) as late,
                  SUM(CASE WHEN a.status = 'Leave' THEN 1 ELSE 0 END) as leave_count
               FROM attendance a
               JOIN students stu ON stu.id = a.student_id
               JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
               JOIN grades g ON g.id = %s
               WHERE a.student_id = %s AND a.subject_id = %s
                 AND stu.school_id = %s AND u.school_id = %s AND g.school_id = stu.school_id""",
            (student['grade_id'], student['id'], sub['id'], session['school_id'], session['school_id']),
            fetch_one=True
        )
        if stats is None:
            current_app.logger.warning(f"Subject attendance query failed for student {student['id']}, subject {sub['id']}")
            stats = {'total': 0, 'present': 0, 'absent': 0, 'late': 0, 'leave_count': 0, 'leave': 0}
        else:
            stats['total'] = int(stats.get('total') or 0)
            stats['present'] = int(stats.get('present') or 0)
            stats['absent'] = int(stats.get('absent') or 0)
            stats['late'] = int(stats.get('late') or 0)
            stats['leave_count'] = int(stats.get('leave_count') or 0)
            stats['leave'] = stats['leave_count']
        sub['stats'] = stats
        total = stats.get('total') or 0
        present = stats.get('present') or 0
        if total > 0:
            sub['percentage'] = round((present / total) * 100, 1)
        else:
            sub['percentage'] = 0
    
    # Detailed view for selected subject
    detailed_records = []
    selected_subject_name = None
    if subject_id:
        selected_subject_name = next(
            subject['subject_name'] for subject in subjects
            if int(subject['id']) == subject_id
        )
        detailed_records = query(
            """SELECT a.date, a.status, a.attendance_duration, a.attendance_notes,
                      a.marked_at, s.subject_name, t.name as teacher_name
               FROM attendance a
               JOIN subjects s ON a.subject_id = s.id
               JOIN students stu ON stu.id = a.student_id
               JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
               JOIN grades g ON g.id = s.grade_id AND g.school_id = stu.school_id
               JOIN sections sec ON sec.id = a.section_id AND sec.grade_id = g.id
               JOIN teachers t ON t.id = a.teacher_id AND t.school_id = stu.school_id
               JOIN users teacher_u ON teacher_u.id = t.user_id AND teacher_u.school_id = t.school_id
               WHERE a.student_id = %s AND a.subject_id = %s AND stu.school_id = %s AND u.school_id = %s
                 AND a.section_id = %s AND teacher_u.school_id = stu.school_id
               ORDER BY a.date DESC, a.marked_at DESC""",
            (student['id'], subject_id, session['school_id'], session['school_id'], section_id),
            fetch=True
        ) or []
    
    return render_template('student/attendance.html', student=student, subjects=subjects,
                         detailed_records=detailed_records, selected_subject=subject_id,
                         selected_subject_name=selected_subject_name)

@student_bp.route('/assignments')
@login_required(['Student'])
def assignments():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))
    
    section_id = student['section_id']
    if not section_id:
        return render_template('student/assignments.html', student=student, assignments=[])
    
    assignments_list = query(
        """SELECT a.*, s.subject_name,
              CASE 
                  WHEN sub.id IS NOT NULL THEN 'Submitted'
                  WHEN a.due_date < NOW() THEN 'Overdue'
                  ELSE 'Pending'
              END as status,
               sub.id AS submission_id, sub.marks_obtained, sub.submitted_at
           FROM assignments a
           JOIN subjects s ON a.subject_id = s.id
           JOIN assignment_sections acs ON a.id = acs.assignment_id
           LEFT JOIN submissions sub ON sub.assignment_id = a.id AND sub.student_id = %s
           JOIN sections sec ON sec.id = acs.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = s.grade_id
           JOIN teachers assignment_teacher ON assignment_teacher.id = a.teacher_id
           JOIN users teacher_u ON teacher_u.id = assignment_teacher.user_id
           WHERE acs.section_id = %s
             AND g.school_id = %s AND assignment_teacher.school_id = g.school_id
             AND teacher_u.school_id = g.school_id
           ORDER BY a.due_date""",
        (student['id'], section_id, session['school_id']),
        fetch=True
    )
    
    return render_template('student/assignments.html', student=student, assignments=assignments_list)

@student_bp.route('/submit/<int:assignment_id>', methods=['POST'])
@login_required(['Student'])
def submit_assignment(assignment_id):
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('auth.logout'))

    assignment = query(
        """SELECT a.id, a.subject_id FROM assignments a
           JOIN assignment_sections acs ON acs.assignment_id = a.id
        JOIN sections sec ON sec.id = acs.section_id
        JOIN grades g ON g.id = sec.grade_id
        JOIN subjects sub ON sub.id = a.subject_id AND sub.grade_id = g.id
        JOIN teachers assignment_teacher ON assignment_teacher.id = a.teacher_id
        JOIN users teacher_u ON teacher_u.id = assignment_teacher.user_id
        JOIN students stu ON stu.id = %s AND stu.section_id = sec.id
        JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
        WHERE a.id = %s AND acs.section_id = %s
          AND g.school_id = %s AND stu.school_id = %s AND u.school_id = %s
          AND assignment_teacher.school_id = g.school_id AND teacher_u.school_id = g.school_id""",
        (student['id'], assignment_id, student['section_id'], session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    if not assignment:
        flash('This assignment is not available to your section.', 'danger')
        return redirect(url_for('student.assignments'))
    
    text_response = request.form.get('text_response', '')
    file = request.files.get('file')
    file_path = None
    
    if file and file.filename:
        try:
            filename = save_validated_upload(
                file,
                current_app.config.get(
                    'PRIVATE_SUBMISSIONS_FOLDER',
                    os.path.join(current_app.instance_path, 'submissions')
                ),
                Config.ALLOWED_EXTENSIONS,
                Config.MAX_CONTENT_LENGTH
            )
        except UploadValidationError as error:
            flash(str(error), 'danger')
            return redirect(url_for('student.assignments'))
        except OSError:
            current_app.logger.exception('Unable to store assignment submission for student %s', student['id'])
            abort(500)
        file_path = f'private/submissions/{filename}'
    
    query(
        """INSERT INTO submissions (assignment_id, student_id, file_path, text_response, submitted_at)
           SELECT a.id, stu.id, %s, %s, NOW()
           FROM assignments a
           JOIN assignment_sections acs ON acs.assignment_id = a.id
           JOIN sections sec ON sec.id = acs.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects sub ON sub.id = a.subject_id AND sub.grade_id = g.id
           JOIN students stu ON stu.id = %s AND stu.section_id = sec.id
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           WHERE a.id = %s AND sec.id = %s AND stu.school_id = %s
             AND u.school_id = %s AND g.school_id = %s
            ON DUPLICATE KEY UPDATE file_path = COALESCE(%s, file_path), text_response = %s, submitted_at = NOW()""",
        (file_path, text_response, student['id'], assignment_id, student['section_id'],
         session['school_id'], session['school_id'], session['school_id'], file_path, text_response)
    )
    
    flash('Assignment submitted successfully.', 'success')
    log_activity(session['user_id'], 'SUBMIT_ASSIGNMENT', f'Submitted assignment {assignment_id}')
    if request.form.get('return_to') == 'course':
        return redirect(url_for('student.course_detail', subject_id=assignment['subject_id']))
    return redirect(url_for('student.assignments'))


@student_bp.route('/submission-file/<int:submission_id>')
@login_required(['Student'])
def submission_file(submission_id):
    student = query(
        """SELECT s.id FROM students s
           JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
           WHERE s.user_id = %s AND s.school_id = %s AND u.school_id = %s""",
        (session['user_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    if not student:
        abort(404)

    submission = query(
        """SELECT sub.file_path FROM submissions sub
           JOIN students s ON s.id = sub.student_id
           JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
           JOIN assignments a ON a.id = sub.assignment_id
           JOIN assignment_sections acs ON acs.assignment_id = a.id AND acs.section_id = s.section_id
           JOIN sections sec ON sec.id = s.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = (SELECT subject_grade.grade_id FROM subjects subject_grade WHERE subject_grade.id = a.subject_id)
           JOIN teachers assignment_teacher ON assignment_teacher.id = a.teacher_id
           JOIN users teacher_u ON teacher_u.id = assignment_teacher.user_id
           WHERE sub.id = %s AND sub.student_id = %s AND s.school_id = %s AND u.school_id = %s
             AND g.school_id = s.school_id AND assignment_teacher.school_id = s.school_id
             AND teacher_u.school_id = s.school_id""",
        (submission_id, student['id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    file_path = _student_submission_upload_path(submission['file_path']) if submission else None
    if not file_path:
        abort(404, description='Your submission file is no longer available. Upload a replacement file.')

    return send_file(
        file_path,
        as_attachment=request.args.get('download') == '1',
        download_name=file_path.name
    )

@student_bp.route('/courses')
@login_required(['Student'])
def courses():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))
    
    section_id = student['section_id']
    if not section_id:
        return render_template('student/courses.html', student=student, courses=[])
    
    courses_list = query(
        """SELECT st.*, s.subject_name, s.id as subject_id, s.type as subject_type,
                  t.name as teacher_name
           FROM subject_teachers st
           JOIN subjects s ON st.subject_id = s.id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = s.grade_id
           JOIN teachers t ON st.teacher_id = t.id AND t.school_id = g.school_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE st.section_id = %s
             AND g.school_id = %s AND u.school_id = %s
           ORDER BY s.subject_name""",
        (section_id, session['school_id'], session['school_id']),
        fetch=True
    )
    
    # Get latest announcements
    announcements = query(
        """SELECT a.* FROM announcements a
           WHERE a.school_id = %s AND a.is_active = 1
           AND (a.target_role = 'All' OR a.target_role = 'Student')
           AND (a.grade_id IS NULL OR a.grade_id = %s)
           AND (a.section_id IS NULL OR a.section_id = %s)
           ORDER BY a.created_at DESC LIMIT 3""",
        (session['school_id'], student['grade_id'], section_id),
        fetch=True
    )
    
    return render_template('student/courses.html', student=student, courses=courses_list, announcements=announcements)


@student_bp.route('/previous-records')
@login_required(['Student'])
def previous_records():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))

    school_id = session.get('school_id')
    records = query(
        """SELECT id, previous_school, previous_grade, academic_year, record_type,
                  subject_name, title, record_date, details, marks_obtained,
                  total_marks, file_path, created_at
           FROM student_previous_academic_records
           WHERE student_id = %s AND school_id = %s
           ORDER BY academic_year DESC, record_date DESC, id DESC""",
        (student['id'], school_id),
        fetch=True
    ) or []
    previous_school_info = query(
        """SELECT previous_school, previous_grade
           FROM admission_applications
           WHERE student_id = %s AND school_id = %s AND status = 'Enrolled'
           ORDER BY enrolled_at DESC, id DESC
           LIMIT 1""",
        (student['id'], school_id),
        fetch_one=True
    )
    return render_template(
        'student/previous_records.html',
        student=student,
        records=records,
        previous_school_info=previous_school_info,
    )


@student_bp.route('/course/<int:subject_id>')
@login_required(['Student'])
def course_detail(subject_id):
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))

    course_teachers = query(
        """SELECT s.id as subject_id, s.subject_name, s.type as subject_type, sec.name as section_name,
                  g.name as grade_name, t.name as teacher_name
           FROM subject_teachers st
           JOIN subjects s ON s.id = st.subject_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = s.grade_id
           JOIN teachers t ON t.id = st.teacher_id AND t.school_id = g.school_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE st.subject_id = %s AND st.section_id = %s
             AND g.school_id = %s AND u.school_id = %s
           ORDER BY t.name""",
        (subject_id, student['section_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    if not course_teachers:
        flash('That course is not assigned to your section.', 'danger')
        return redirect(url_for('student.courses'))

    course = course_teachers[0]
    teacher_names = list(dict.fromkeys(row['teacher_name'] for row in course_teachers))

    materials = query(
        """SELECT cm.*, t.name as teacher_name
           FROM course_materials cm
           JOIN teachers t ON t.id = cm.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = cm.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = (SELECT subject_grade.grade_id FROM subjects subject_grade WHERE subject_grade.id = cm.subject_id)
           WHERE cm.subject_id = %s AND cm.section_id = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = t.school_id
           ORDER BY cm.uploaded_at ASC, cm.id ASC""",
        (subject_id, student['section_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    for material in materials:
        material['file_available'] = bool(_student_material_upload_path(material.get('file_path')))

    assignments = query(
        """SELECT a.*, sub.id as submission_id, sub.file_path as submission_file,
                  sub.text_response as submission_text, sub.submitted_at,
                  sub.marks_obtained,
                  CASE
                      WHEN sub.id IS NOT NULL THEN 'Submitted'
                      WHEN a.due_date < NOW() THEN 'Overdue'
                      ELSE 'Pending'
                  END as status
           FROM assignments a
           JOIN assignment_sections acs ON acs.assignment_id = a.id
           LEFT JOIN submissions sub ON sub.assignment_id = a.id AND sub.student_id = %s
           JOIN sections sec ON sec.id = acs.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects s ON s.id = a.subject_id AND s.grade_id = g.id
           JOIN teachers assignment_teacher ON assignment_teacher.id = a.teacher_id
           JOIN users teacher_u ON teacher_u.id = assignment_teacher.user_id
           WHERE a.subject_id = %s AND acs.section_id = %s AND g.school_id = %s
             AND assignment_teacher.school_id = g.school_id AND teacher_u.school_id = g.school_id
           ORDER BY a.due_date ASC, a.id ASC""",
        (student['id'], subject_id, student['section_id'], session['school_id']),
        fetch=True
    ) or []
    for assignment in assignments:
        assignment['submission_file_available'] = bool(
            _student_submission_upload_path(assignment.get('submission_file'))
        )

    previous_course_records = query(
        """SELECT id, previous_school, previous_grade, academic_year, record_type,
                  subject_name, title, record_date, details, marks_obtained,
                  total_marks, file_path
           FROM student_previous_academic_records
           WHERE student_id = %s AND school_id = %s
             AND LOWER(TRIM(subject_name)) = LOWER(TRIM(%s))
           ORDER BY academic_year DESC, record_date DESC, id DESC""",
        (student['id'], session['school_id'], course['subject_name']),
        fetch=True
    ) or []

    return render_template(
        'student/course.html', student=student, course=course,
        teacher_names=teacher_names, materials=materials, assignments=assignments,
        previous_course_records=previous_course_records,
    )

@student_bp.route('/results')
@login_required(['Student'])
def results():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))

    results = query(
        """SELECT r.*, s.subject_name, s.type as subject_type
           FROM results r
           JOIN subjects s ON r.subject_id = s.id
           JOIN students stu ON stu.id = r.student_id
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           JOIN grades g ON g.id = s.grade_id AND g.school_id = stu.school_id
           WHERE r.student_id = %s AND stu.school_id = %s AND u.school_id = %s
           ORDER BY r.exam_date DESC, s.subject_name""",
        (student['id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    board_results = query(
        """SELECT entries.subject_name, entries.marks_obtained,
                  entries.total_marks, batch.received_date AS exam_date,
                  candidate.external_roll_number, 'Board' AS exam_type,
                  COALESCE(entries.board_grade_gpa, entries.grade_label) AS grade,
                  'Theory / Practical' AS subject_type
           FROM board_result_entries entries
           JOIN board_result_candidates candidate
             ON candidate.id = entries.candidate_id
            AND candidate.school_id = entries.school_id
           JOIN board_result_publications publication
             ON publication.id = candidate.publication_id
            AND publication.school_id = candidate.school_id
           JOIN board_marksheet_batches batch
             ON batch.id = publication.batch_id
            AND batch.school_id = publication.school_id
           WHERE candidate.student_id = %s AND candidate.school_id = %s
             AND publication.published_at IS NOT NULL
           ORDER BY batch.received_date DESC, entries.subject_name""",
        (student['id'], session['school_id']),
        fetch=True
    ) or []
    results.extend(board_results)
    results.sort(
        key=lambda result: (
            result.get('exam_date') is not None,
            result.get('exam_date'),
        ),
        reverse=True,
    )

    grouped = {}
    for r in results:
        if r['subject_name'] not in grouped:
            grouped[r['subject_name']] = []
        grouped[r['subject_name']].append(r)

    return render_template(
        'student/results.html',
        student=student,
        grouped_results=grouped,
        grade_level=grade_level_from_name(student.get('grade_name')),
    )


@student_bp.route('/fees')
@login_required(['Student'])
def fees():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))

    months = month_list()
    records = query(
        """SELECT sf.*, COALESCE(fs.amount, 0) as amount
           FROM student_fees sf
           JOIN students s ON sf.student_id = s.id
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
           LEFT JOIN fee_structure fs ON g.id = fs.grade_id
           JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
           WHERE sf.student_id = %s AND s.school_id = %s AND u.school_id = %s""",
        (student['id'], session['school_id'], session['school_id']),
        fetch=True
    )
    fee_map = {row['month_year']: row for row in (records or [])}

    return render_template('student/fees.html', student=student, months=months, fee_map=fee_map)


@student_bp.route('/leave', methods=['GET', 'POST'])
@login_required(['Student'])
def leave():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))

    if request.method == 'POST':
        from_date = request.form.get('from_date')
        to_date = request.form.get('to_date')
        reason = request.form.get('reason', '').strip()
        if not from_date or not to_date or not reason:
            flash('Please fill all leave fields.', 'danger')
            return redirect(url_for('student.leave'))
        try:
            parsed_from_date = date.fromisoformat(from_date)
            parsed_to_date = date.fromisoformat(to_date)
        except ValueError:
            flash('Enter valid leave dates.', 'danger')
            return redirect(url_for('student.leave'))
        if parsed_to_date < parsed_from_date:
            flash('The end date cannot be before the start date.', 'danger')
            return redirect(url_for('student.leave'))

        leave_policy = load_school_leave_policy(session['school_id'], query_fn=query)
        reviewer_role = (
            'FA'
            if (
                (parsed_to_date - parsed_from_date).days + 1
                <= leave_policy['student_fa_threshold_days']
            )
            else 'Principal'
        )
        attachment = request.files.get('attachment')
        attachment_path = None
        attachment_folder = os.path.join(
            current_app.config.get(
                'PRIVATE_DOCUMENTS_FOLDER',
                os.path.join(current_app.instance_path, 'student_documents')
            ),
            'leave_attachments'
        )
        if attachment and attachment.filename:
            try:
                attachment_path = save_validated_upload(
                    attachment,
                    attachment_folder,
                    {'pdf', 'png', 'jpg', 'jpeg'},
                    current_app.config.get('MAX_CONTENT_LENGTH', Config.MAX_CONTENT_LENGTH)
                )
            except UploadValidationError as error:
                flash(str(error), 'danger')
                return redirect(url_for('student.leave'))
            except OSError:
                current_app.logger.exception('Could not save student leave attachment.')
                flash('The attachment could not be saved. Please try again.', 'danger')
                return redirect(url_for('student.leave'))

        teacher = query(
            """SELECT st.teacher_id FROM subject_teachers st
               JOIN teachers t ON t.id = st.teacher_id
               JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
               JOIN sections sec ON sec.id = st.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE st.section_id = %s AND t.school_id = %s
                 AND u.school_id = %s AND g.school_id = %s
               ORDER BY st.teacher_id LIMIT 1""",
            (student['section_id'], session['school_id'], session['school_id'], session['school_id']),
            fetch_one=True
        )
        leave_id = query(
            """INSERT INTO leave_applications
               (student_id, teacher_id, from_date, to_date, reason, reviewer_role, attachment_path)
               SELECT stu.id, t.id, %s, %s, %s, %s, %s
               FROM students stu
               JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
               LEFT JOIN teachers t ON t.id = %s AND t.school_id = stu.school_id
               LEFT JOIN users teacher_u ON teacher_u.id = t.user_id AND teacher_u.school_id = t.school_id
               JOIN sections sec ON sec.id = stu.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE stu.id = %s AND stu.school_id = %s AND u.school_id = %s
                 AND g.school_id = %s AND (t.id IS NULL OR teacher_u.id IS NOT NULL)""",
            (from_date, to_date, reason, reviewer_role, attachment_path,
             teacher['teacher_id'] if teacher else None,
             student['id'], session['school_id'], session['school_id'], session['school_id'])
        )
        if not leave_id:
            if attachment_path:
                try:
                    os.remove(os.path.join(attachment_folder, attachment_path))
                except OSError:
                    current_app.logger.exception('Could not remove an unclaimed leave attachment.')
            flash('Your leave application could not be submitted. Please try again.', 'danger')
            return redirect(url_for('student.leave'))

        review_link = (
            url_for('fa.leave_requests')
            if reviewer_role == 'FA'
            else url_for('principal.leave_requests')
        )
        notify_school_role(
            session['school_id'],
            reviewer_role,
            f'{student["name"]} submitted a leave request for {from_date} to {to_date}.',
            'info',
            review_link
        )
        if reviewer_role == 'FA':
            flash('Leave application submitted to the Faculty Advisor.', 'success')
        else:
            flash('Leave application submitted to the Principal for review.', 'success')
        return redirect(url_for('student.leave'))

    leave_policy = load_school_leave_policy(session['school_id'], query_fn=query)
    applications = query(
        """SELECT la.* FROM leave_applications la
           JOIN students s ON s.id = la.student_id
           JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
           WHERE la.student_id = %s AND s.school_id = %s AND u.school_id = %s
           ORDER BY la.created_at DESC""",
        (student['id'], session['school_id'], session['school_id']),
        fetch=True
    )
    return render_template(
        'student/leave.html',
        student=student,
        applications=applications,
        student_fa_threshold_days=leave_policy['student_fa_threshold_days']
    )


@student_bp.route('/leave/<int:leave_id>/attachment')
@login_required(['Student', 'FA', 'Principal', 'Teacher'])
def leave_attachment(leave_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    leave = query(
        """SELECT la.attachment_path, la.status, la.from_date, la.to_date,
                  s.user_id, s.section_id
           FROM leave_applications la
           JOIN students s ON s.id = la.student_id
           JOIN users student_user
             ON student_user.id = s.user_id
            AND student_user.school_id = s.school_id
           WHERE la.id = %s AND s.school_id = %s
             AND student_user.school_id = %s""",
        (leave_id, school_id, school_id),
        fetch_one=True
    )
    if not leave or not leave.get('attachment_path'):
        abort(404)

    role = session.get('user_type')
    if role == 'Student' and leave['user_id'] != session.get('user_id'):
        abort(404)
    if role == 'Teacher':
        if leave['status'] != 'Approved':
            abort(404)
        teacher = query(
            """SELECT id FROM teachers
               WHERE user_id = %s AND school_id = %s""",
            (session.get('user_id'), school_id),
            fetch_one=True
        )
        if not teacher or not teacher_is_first_period_for_leave(
            teacher['id'], leave['section_id'], leave['from_date'], leave['to_date'], school_id
        ):
            abort(404)

    filename = leave['attachment_path']
    if Path(filename).name != filename or '/' in filename or '\\' in filename:
        abort(404)
    private_root = Path(current_app.config.get(
        'PRIVATE_DOCUMENTS_FOLDER',
        os.path.join(current_app.instance_path, 'student_documents')
    )).resolve()
    attachment_root = (private_root / 'leave_attachments').resolve()
    file_path = (attachment_root / filename).resolve()
    try:
        file_path.relative_to(attachment_root)
    except ValueError:
        abort(404)
    if not file_path.is_file():
        abort(404)
    return send_file(file_path, as_attachment=True, download_name=file_path.name)


@student_bp.route('/id-card')
@login_required(['Student'])
def id_card():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))
    return render_template('student/id_card.html', student=student)


@student_bp.route('/exam-schedule')
@login_required(['Student'])
def exam_schedule():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))

    exams = query(
        """SELECT es.*, s.subject_name
           FROM exam_schedule es
           JOIN subjects s ON es.subject_id = s.id
           JOIN grades g ON g.id = es.grade_id AND g.id = s.grade_id
           WHERE es.grade_id = %s AND g.school_id = %s
           ORDER BY es.exam_date ASC""",
        (student['grade_id'], session['school_id']),
        fetch=True
    )
    return render_template('student/exam_schedule.html', student=student, exams=exams)

@student_bp.route('/timetable')
@login_required(['Student'])
def timetable():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))

    school_id = session['school_id']
    days, periods = load_school_grid(query, school_id)
    if not days:
        days = list(DAYS)
    if not periods:
        periods = [
            {'period': period_number, 'label': f'Period {period_number}', 'start_time': None, 'end_time': None}
            for period_number in range(1, MAX_PERIODS + 1)
        ]
    breaks = query(
        """SELECT label, after_period, start_time, end_time
           FROM school_timetable_breaks WHERE school_id = %s
           ORDER BY after_period""",
        (school_id,),
        fetch=True
    ) or []
    
    section_id = student['section_id']
    if not section_id:
        return render_template(
            'student/timetable.html',
            student=student,
            timetable={},
            days=days,
            periods=periods,
            breaks=breaks,
        )
    
    timetable_data = query(
        """SELECT tt.*, s.subject_name, t.name as teacher_name, tt.start_time, tt.end_time
           FROM timetable tt
           JOIN subjects s ON tt.subject_id = s.id
           JOIN teachers t ON tt.teacher_id = t.id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = tt.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = s.grade_id
           WHERE tt.section_id = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s
           ORDER BY FIELD(tt.day, 'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'), tt.period""",
        (section_id, school_id, school_id, school_id),
        fetch=True
    )
    
    current_day_set = set(days)
    current_periods = list(periods)
    current_period_numbers = {int(period['period']) for period in current_periods}
    for slot in (timetable_data or []):
        if slot['day'] in DAYS:
            current_day_set.add(slot['day'])
        period_number = int(slot['period'])
        if period_number not in current_period_numbers:
            current_periods.append({
                'period': period_number,
                'label': f'Period {period_number}',
                'start_time': slot.get('start_time'),
                'end_time': slot.get('end_time'),
            })
            current_period_numbers.add(period_number)
    current_days = [day for day in DAYS if day in current_day_set]
    current_periods = sorted(current_periods, key=lambda item: int(item['period']))

    # Organize by day
    organized = {day: [] for day in current_days}
    for slot in (timetable_data or []):
        slot['start_time'] = format_time(slot.get('start_time'))
        slot['end_time'] = format_time(slot.get('end_time'))
        if slot.get('day') in organized:
            organized[slot['day']].append(slot)
    
    return render_template(
        'student/timetable.html',
        student=student,
        timetable=organized,
        days=current_days,
        periods=current_periods,
        breaks=breaks,
    )

@student_bp.route('/homework')
@login_required(['Student'])
def homework():
    student = get_student_record()
    if not student or student['status'] == 'PendingLogin':
        return redirect(url_for('student.dashboard'))
    
    section_id = student['section_id']
    if not section_id:
        return render_template('student/homework.html', student=student, homework_list=[])
    
    homework_list = query(
        """SELECT h.*, s.subject_name,
              CASE 
                  WHEN hs.id IS NOT NULL THEN 'Submitted'
                  WHEN h.due_date < NOW() THEN 'Overdue'
                  ELSE 'Pending'
              END as status,
               hs.id AS submission_id, hs.marks_obtained, hs.submitted_at
           FROM homework h
           JOIN subjects s ON h.subject_id = s.id
           LEFT JOIN homework_submissions hs ON hs.homework_id = h.id AND hs.student_id = %s
           JOIN sections sec ON sec.id = h.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = s.grade_id
           JOIN teachers homework_teacher ON homework_teacher.id = h.teacher_id
           JOIN users teacher_u ON teacher_u.id = homework_teacher.user_id
           WHERE h.section_id = %s AND g.school_id = %s
             AND homework_teacher.school_id = g.school_id AND teacher_u.school_id = g.school_id
           ORDER BY h.due_date""",
        (student['id'], section_id, session['school_id']),
        fetch=True
    )
    
    return render_template('student/homework.html', student=student, homework_list=homework_list)

@student_bp.route('/submit-homework/<int:homework_id>', methods=['POST'])
@login_required(['Student'])
def submit_homework(homework_id):
    student = get_student_record()
    if not student:
        return redirect(url_for('auth.logout'))

    homework = query(
        """SELECT h.id FROM homework h
           JOIN sections sec ON sec.id = h.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects sub ON sub.id = h.subject_id AND sub.grade_id = g.id
           JOIN teachers homework_teacher ON homework_teacher.id = h.teacher_id
           JOIN users teacher_u ON teacher_u.id = homework_teacher.user_id
           JOIN students stu ON stu.id = %s AND stu.section_id = sec.id
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           WHERE h.id = %s AND h.section_id = %s
             AND g.school_id = %s AND stu.school_id = %s AND u.school_id = %s
             AND homework_teacher.school_id = g.school_id AND teacher_u.school_id = g.school_id""",
        (student['id'], homework_id, student['section_id'], session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    if not homework:
        flash('This assigned work is not available to your section.', 'danger')
        return redirect(url_for('student.homework'))
    
    text_response = request.form.get('text_response', '')
    file = request.files.get('file')
    file_path = None
    
    if file and file.filename:
        try:
            filename = save_validated_upload(
                file,
                current_app.config.get(
                    'PRIVATE_SUBMISSIONS_FOLDER',
                    os.path.join(current_app.instance_path, 'submissions')
                ),
                Config.ALLOWED_EXTENSIONS,
                Config.MAX_CONTENT_LENGTH
            )
        except UploadValidationError as error:
            flash(str(error), 'danger')
            return redirect(url_for('student.homework'))
        except OSError:
            current_app.logger.exception('Unable to store homework submission for student %s', student['id'])
            abort(500)
        file_path = f'private/submissions/{filename}'
    
    query(
        """INSERT INTO homework_submissions (homework_id, student_id, file_path, text_response, submitted_at)
           SELECT h.id, stu.id, %s, %s, NOW()
           FROM homework h
           JOIN sections sec ON sec.id = h.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects sub ON sub.id = h.subject_id AND sub.grade_id = g.id
           JOIN teachers homework_teacher ON homework_teacher.id = h.teacher_id
           JOIN users teacher_u ON teacher_u.id = homework_teacher.user_id
           JOIN students stu ON stu.id = %s AND stu.section_id = sec.id
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           WHERE h.id = %s AND sec.id = %s AND stu.school_id = %s
             AND u.school_id = %s AND g.school_id = %s
             AND homework_teacher.school_id = g.school_id AND teacher_u.school_id = g.school_id
            ON DUPLICATE KEY UPDATE file_path = COALESCE(%s, file_path), text_response = %s, submitted_at = NOW()""",
        (file_path, text_response, student['id'], homework_id, student['section_id'],
         session['school_id'], session['school_id'], session['school_id'], file_path, text_response)
    )
    
    flash('Assigned work submitted successfully.', 'success')
    log_activity(session['user_id'], 'SUBMIT_HOMEWORK', f'Submitted homework {homework_id}')
    return redirect(url_for('student.homework'))
