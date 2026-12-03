from flask import Blueprint, current_app, request, redirect, url_for, flash, session, jsonify, abort, send_file
from utils.mobile_responses import render_template
from datetime import datetime, date
from decimal import Decimal, InvalidOperation
from database.connection import (
    query,
    transaction,
    transaction_with_insert_id,
    format_time,
    format_time_24,
)
from routes.auth_routes import login_required, log_activity
from routes.ai_helper import call_ai, extract_material_text
import os
from pathlib import Path
from config import Config
from security.file_uploads import UploadValidationError, save_validated_upload
from routes.leave_workflow import (
    load_school_leave_policy,
    notify_school_role,
    teacher_is_first_period_for_leave,
)
from routes.timetable_scheduler import (
    DAYS,
    MAX_PERIODS,
    availability_write_queries,
    load_school_grid,
    load_school_day_period_counts,
    parse_availability,
)
from routes.academic_helpers import grade_level_from_name, INTERNAL_EXAM_TYPES

teacher_bp = Blueprint('teacher', __name__, url_prefix='/teacher')

def get_teacher_id():
    """Get teacher record ID for current user."""
    school_id = session.get('school_id')
    if school_id is None:
        return None
    return query(
        """SELECT t.id, t.name FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE t.user_id = %s AND t.school_id = %s AND u.school_id = %s""",
        (session['user_id'], school_id, school_id),
        fetch_one=True
    )


def _first_period_attendance_assignment(teacher_id, subject_id, section_id, day):
    school_id = session.get('school_id')
    if school_id is None:
        return None
    return query(
        """SELECT st.id FROM timetable tt
           JOIN subject_teachers st
             ON st.teacher_id = tt.teacher_id
            AND st.subject_id = tt.subject_id
            AND st.section_id = tt.section_id
           JOIN teachers t ON t.id = tt.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = tt.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects sub ON sub.id = tt.subject_id AND sub.grade_id = g.id
           WHERE tt.teacher_id = %s AND tt.subject_id = %s AND tt.section_id = %s
             AND tt.day = %s AND tt.period = 1
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (teacher_id, subject_id, section_id, day, school_id, school_id, school_id),
        fetch_one=True
    )


def _attendance_audit_details(subject_id, section_id, attendance_date, status_counts):
    marked_count = sum(status_counts.values())
    status_summary = ', '.join(
        f'{status}: {status_counts[status]}'
        for status in ('Present', 'Absent', 'Late', 'Leave')
    )
    return (
        f'Attendance for subject {subject_id}, section {section_id}, on {attendance_date}: '
        f'{marked_count} student(s) marked ({status_summary})'
    )


def _schedule_period_status(start_time, end_time, current_time):
    start = datetime.strptime(format_time_24(start_time), '%H:%M').time()
    end = datetime.strptime(format_time_24(end_time), '%H:%M').time()
    if current_time < start:
        return 'upcoming'
    if current_time >= end:
        return 'completed'
    return 'in_progress'


@teacher_bp.route('/dashboard')
@login_required(['Teacher'])
def dashboard():
    teacher_record = get_teacher_id()
    if not teacher_record:
        flash('Teacher profile not found. Contact administrator.', 'danger')
        return redirect(url_for('auth.logout'))
    
    teacher_id = teacher_record['id']
    
    # Get assigned courses with pending assignment counts
    courses = query(
        """SELECT st.*, s.subject_name, s.type, sec.name as section_name, g.name as grade_name,
              (SELECT COUNT(*)
               FROM students stu
               JOIN users stu_u ON stu_u.id = stu.user_id AND stu_u.school_id = stu.school_id
               WHERE stu.section_id = sec.id AND stu.status = 'Active'
                 AND stu.school_id = g.school_id AND stu_u.school_id = g.school_id) as student_count,
              (SELECT COUNT(DISTINCT a.id)
               FROM assignments a
               JOIN assignment_sections acs ON acs.assignment_id = a.id
               JOIN teachers assignment_teacher ON assignment_teacher.id = a.teacher_id
               JOIN sections assignment_section ON assignment_section.id = acs.section_id
               JOIN grades assignment_grade ON assignment_grade.id = assignment_section.grade_id
               WHERE a.teacher_id = st.teacher_id AND a.subject_id = st.subject_id
                 AND acs.section_id = st.section_id
                 AND assignment_teacher.school_id = g.school_id
                 AND assignment_grade.school_id = g.school_id) as total_assignments,
              (SELECT COUNT(*)
               FROM assignments a
               JOIN assignment_sections acs ON acs.assignment_id = a.id
               JOIN students stu ON stu.section_id = acs.section_id AND stu.status = 'Active'
               JOIN users stu_u ON stu_u.id = stu.user_id AND stu_u.school_id = stu.school_id
               JOIN sections assignment_section ON assignment_section.id = acs.section_id
               JOIN grades assignment_grade ON assignment_grade.id = assignment_section.grade_id
               JOIN teachers assignment_teacher ON assignment_teacher.id = a.teacher_id
               WHERE a.teacher_id = st.teacher_id AND a.subject_id = st.subject_id
                 AND acs.section_id = st.section_id AND a.due_date >= NOW()
                 AND stu.school_id = g.school_id AND stu_u.school_id = g.school_id
                 AND assignment_teacher.school_id = g.school_id
                 AND assignment_grade.school_id = g.school_id
                 AND NOT EXISTS (
                     SELECT 1 FROM submissions sub
                     JOIN students submitted_stu ON submitted_stu.id = sub.student_id
                     JOIN users submitted_u ON submitted_u.id = submitted_stu.user_id
                     WHERE sub.assignment_id = a.id AND sub.student_id = stu.id
                       AND submitted_stu.school_id = g.school_id
                       AND submitted_u.school_id = g.school_id
                 )) as pending_assignments
           FROM subject_teachers st
           JOIN subjects s ON st.subject_id = s.id
           JOIN sections sec ON st.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id AND g.id = s.grade_id
           JOIN teachers owner_t ON owner_t.id = st.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           WHERE st.teacher_id = %s
             AND owner_t.school_id = %s AND owner_u.school_id = %s AND g.school_id = %s
           ORDER BY g.name, sec.name, s.subject_name""",
        (teacher_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    )
    
    # Get latest assignment ID per course for "view submissions" link
    for course in courses:
        latest = query(
            """SELECT a.id FROM assignments a
                    JOIN assignment_sections acs ON acs.assignment_id = a.id
                    JOIN sections sec ON sec.id = acs.section_id
                    JOIN grades g ON g.id = sec.grade_id
                    JOIN teachers owner_t ON owner_t.id = a.teacher_id
                    WHERE a.teacher_id = %s AND a.subject_id = %s AND acs.section_id = %s
                      AND owner_t.school_id = %s AND g.school_id = %s
               ORDER BY a.created_at DESC LIMIT 1""",
                (teacher_id, course['subject_id'], course['section_id'], session['school_id'], session['school_id']),
            fetch_one=True
        )
        course['next_assignment_id'] = latest['id'] if latest else 0
    
    # Today's schedule
    dashboard_now = datetime.now()
    today = dashboard_now.date()
    day_name = today.strftime('%A')
    schedule = query(
        """SELECT tt.*, s.subject_name, sec.name as section_name,
                  g.name as grade_name,
                  CONCAT(g.name, ' - ', sec.name) as section_label
           FROM timetable tt
           JOIN subjects s ON tt.subject_id = s.id
           JOIN sections sec ON tt.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id AND g.id = s.grade_id
           JOIN teachers owner_t ON owner_t.id = tt.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           WHERE tt.teacher_id = %s AND tt.day = %s
             AND owner_t.school_id = %s AND owner_u.school_id = %s AND g.school_id = %s
           ORDER BY tt.period""",
        (teacher_id, day_name, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    )
    for slot in (schedule or []):
        slot['start_time'] = format_time(slot.get('start_time'))
        slot['end_time'] = format_time(slot.get('end_time'))
        slot['period_status'] = _schedule_period_status(
            slot['start_time'], slot['end_time'], dashboard_now.time()
        )
    
    # Pending grading
    pending_result = query(
        """SELECT COUNT(*) as count
           FROM submissions sub
           JOIN assignments a ON sub.assignment_id = a.id
           JOIN students stu ON stu.id = sub.student_id
           JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades student_g ON student_g.id = sec.grade_id
           JOIN teachers owner_t ON owner_t.id = a.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           JOIN subjects s ON s.id = a.subject_id
           JOIN grades g ON g.id = s.grade_id AND g.id = student_g.id
           WHERE a.teacher_id = %s AND sub.marks_obtained IS NULL
             AND owner_t.school_id = %s AND owner_u.school_id = %s
             AND stu.school_id = %s AND student_u.school_id = %s AND g.school_id = %s""",
        (teacher_id, session['school_id'], session['school_id'], session['school_id'],
         session['school_id'], session['school_id']),
        fetch_one=True
    )
    pending_grading = pending_result['count'] if pending_result else 0

    # Attendance totals across every class this teacher handles
    attendance_totals = query(
        """SELECT COUNT(*) as total,
               SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present,
               SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END) as absent,
               SUM(CASE WHEN a.status = 'Late' THEN 1 ELSE 0 END) as late,
               SUM(CASE WHEN a.status = 'Leave' THEN 1 ELSE 0 END) as leave_count
           FROM attendance a
           JOIN students stu ON stu.id = a.student_id AND stu.section_id = a.section_id
           JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
           JOIN teachers owner_t ON owner_t.id = a.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           JOIN sections sec ON sec.id = a.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE a.teacher_id = %s AND owner_t.school_id = %s
             AND owner_u.school_id = %s AND g.school_id = %s
             AND stu.school_id = g.school_id AND student_u.school_id = g.school_id""",
        (teacher_id, session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    ) or {}
    attendance_totals = {key: int(value or 0) for key, value in attendance_totals.items()}
    attendance_totals['percentage'] = (
        round(attendance_totals['present'] / attendance_totals['total'] * 100, 1)
        if attendance_totals['total'] else 0
    )

    # Per-course attendance totals
    course_attendance = query(
        """        SELECT a.section_id, a.subject_id, COUNT(*) as total,
               SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present
           FROM attendance a
           JOIN students stu ON stu.id = a.student_id AND stu.section_id = a.section_id
           JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
           JOIN teachers owner_t ON owner_t.id = a.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           JOIN sections sec ON sec.id = a.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE a.teacher_id = %s AND owner_t.school_id = %s
             AND owner_u.school_id = %s AND g.school_id = %s
             AND stu.school_id = g.school_id AND student_u.school_id = g.school_id
           GROUP BY a.section_id, a.subject_id""",
        (teacher_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    course_attendance_map = {
        (row['section_id'], row['subject_id']): row for row in course_attendance
    }
    for course in courses:
        summary = course_attendance_map.get(
            (course['section_id'], course['subject_id']), {}
        )
        course['attendance_total'] = int(summary.get('total') or 0)
        course['attendance_present'] = int(summary.get('present') or 0)
        course['attendance_pct'] = (
            round(course['attendance_present'] / course['attendance_total'] * 100, 1)
            if course['attendance_total'] else 0
        )

    school_breaks = query(
        """SELECT label, after_period, start_time, end_time
           FROM school_timetable_breaks WHERE school_id = %s
           ORDER BY after_period""",
        (session['school_id'],),
        fetch=True
    ) or []
    
    return render_template('teacher/dashboard.html', 
                         teacher_id=teacher_id, teacher_name=teacher_record['name'],
                         courses=courses, schedule=schedule,
                         pending_grading=pending_grading,
                         attendance_totals=attendance_totals,
                         school_breaks=school_breaks,
                         now=dashboard_now)


@teacher_bp.route('/availability', methods=['GET', 'POST'])
@login_required(['Teacher'])
def availability():
    school_id = session.get('school_id')
    teacher_record = get_teacher_id()
    if not teacher_record:
        flash('Teacher profile not found. Contact administrator.', 'danger')
        return redirect(url_for('auth.logout'))

    days, periods = load_school_grid(query, school_id)
    if not days or not periods:
        days = list(DAYS)
        periods = [
            {
                'period': period_number,
                'label': f'Period {period_number}',
                'start_time': None,
                'end_time': None,
            }
            for period_number in range(1, MAX_PERIODS + 1)
        ]
        setup_pending = True
    else:
        setup_pending = False

    if request.method == 'POST':
        if setup_pending:
            flash('Your FA must configure the school periods before availability can be submitted.', 'warning')
            return redirect(url_for('teacher.availability'))
        period_counts = (
            {}
            if setup_pending
            else load_school_day_period_counts(
                query,
                school_id,
                days,
                len(periods),
            )
        )
        selected = parse_availability(
            request.form.getlist('available_slots'),
            days,
            periods,
            period_counts,
        )
        if selected is None:
            flash('Availability contains a slot outside the current school timetable.', 'danger')
            return redirect(url_for('teacher.availability'))
        if not transaction(availability_write_queries(
            school_id, teacher_record['id'], selected, 'Submitted'
        )):
            flash('Availability could not be submitted. Please try again.', 'danger')
            return redirect(url_for('teacher.availability'))
        notify_school_role(
            school_id,
            'FA',
            f"{teacher_record['name']} submitted availability for timetable review.",
            'info',
            url_for('fa.teacher_availability'),
        )
        flash('Your availability was submitted to the Faculty Advisor for review.', 'success')
        return redirect(url_for('teacher.availability'))

    availability_rows = query(
        """SELECT day, period FROM teacher_availability
           WHERE teacher_id = %s AND school_id = %s""",
        (teacher_record['id'], school_id),
        fetch=True
    ) or []
    selected_slots = {(row['day'], int(row['period'])) for row in availability_rows}
    submission = query(
        """SELECT status, submitted_at, reviewed_at
           FROM teacher_availability_submissions
           WHERE teacher_id = %s AND school_id = %s""",
        (teacher_record['id'], school_id),
        fetch_one=True
    )
    period_counts = (
        {}
        if setup_pending
        else load_school_day_period_counts(
            query,
            school_id,
            days,
            len(periods),
        )
    )
    return render_template(
        'timetable/availability_form.html',
        mode='teacher',
        teacher=teacher_record,
        days=days,
        periods=periods,
        selected_slots=selected_slots,
        submission=submission,
        setup_pending=setup_pending,
        period_counts=period_counts,
    )


@teacher_bp.route('/course/<int:subject_id>/<int:section_id>')
@login_required(['Teacher'])
def course(subject_id, section_id):
    teacher_record = get_teacher_id()
    if not teacher_record:
        return redirect(url_for('auth.logout'))
    
    teacher_id = teacher_record['id']
    
    # Verify assignment
    assignment = query(
        """SELECT st.* FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects s ON s.id = st.subject_id AND s.grade_id = g.id
           WHERE st.teacher_id = %s AND st.subject_id = %s AND st.section_id = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (teacher_id, subject_id, section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    
    if not assignment:
        flash('You are not assigned to this course.', 'danger')
        return redirect(url_for('teacher.dashboard'))
    
    # Get subject, section, grade info
    course_info = query(
        """SELECT s.subject_name, s.type, sec.name as section_name, g.name as grade_name, sec.id as section_id, g.id as grade_id
           FROM subjects s
           JOIN sections sec ON %s = sec.id
           JOIN grades g ON sec.grade_id = g.id
           WHERE s.id = %s AND sec.grade_id = s.grade_id AND g.school_id = %s""",
        (section_id, subject_id, session['school_id']),
        fetch_one=True
    )
    is_board_class = grade_level_from_name(
        course_info.get('grade_name') if course_info else None
    ) in {9, 10, 11, 12}
    
    today = date.today()
    attendance_allowed = bool(_first_period_attendance_assignment(
        teacher_id, subject_id, section_id, today.strftime('%A')
    ))

    # Get students
    students = query(
        """SELECT stu.*,
                  COALESCE(att.present_total, 0) as present_total,
                  COALESCE(att.absent_total, 0) as absent_total,
                  att.today_status
           FROM students stu
           LEFT JOIN (
               SELECT a.student_id,
                      SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present_total,
                      SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END) as absent_total,
                      MAX(CASE WHEN a.date = %s THEN a.status END) as today_status
               FROM attendance a
               JOIN students stu ON stu.id = a.student_id
               JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
               WHERE a.section_id = %s AND a.subject_id = %s
                 AND stu.school_id = %s AND u.school_id = %s
               GROUP BY a.student_id
           ) att ON att.student_id = stu.id
           JOIN users student_user ON student_user.id = stu.user_id AND student_user.school_id = stu.school_id
           JOIN sections student_section ON student_section.id = stu.section_id
           JOIN grades student_grade ON student_grade.id = student_section.grade_id
           WHERE stu.section_id = %s AND stu.status = 'Active'
             AND stu.school_id = %s AND student_user.school_id = %s
             AND student_grade.school_id = %s
           ORDER BY stu.roll_number""",
        (today, section_id, subject_id, session['school_id'], session['school_id'],
         section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    )
    
    # Get assignments for this teacher+section
    assignments = query(
        """SELECT a.* FROM assignments a
           JOIN assignment_sections acs ON a.id = acs.assignment_id
        JOIN sections sec ON sec.id = acs.section_id
        JOIN grades g ON g.id = sec.grade_id
        JOIN teachers owner_t ON owner_t.id = a.teacher_id
        WHERE a.teacher_id = %s AND acs.section_id = %s AND a.subject_id = %s
          AND owner_t.school_id = %s AND g.school_id = %s
        ORDER BY a.due_date DESC""",
          (teacher_id, section_id, subject_id, session['school_id'], session['school_id']),
        fetch=True
    )

    materials = query(
        """SELECT cm.* FROM course_materials cm
           JOIN teachers t ON t.id = cm.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = cm.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects s ON s.id = cm.subject_id AND s.grade_id = g.id
           WHERE cm.teacher_id = %s AND cm.subject_id = %s AND cm.section_id = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s
           ORDER BY uploaded_at DESC""",
        (teacher_id, subject_id, section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    for material in materials:
        material['file_available'] = bool(_material_upload_path(material.get('file_path')))

    course_results = query(
        """SELECT r.id, r.exam_type, r.marks_obtained, r.total_marks, r.grade, r.exam_date,
                  stu.name as student_name, stu.roll_number
           FROM results r
           JOIN students stu ON stu.id = r.student_id
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = (SELECT subject_grade.grade_id FROM subjects subject_grade WHERE subject_grade.id = r.subject_id)
           WHERE r.subject_id = %s AND stu.section_id = %s
             AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s
           ORDER BY r.exam_date DESC, stu.roll_number, stu.name
           LIMIT 100""",
        (subject_id, section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    
    # Check if attendance already marked today
    attendance_marked = query(
        """SELECT COUNT(*) as count FROM attendance a
        JOIN students stu ON stu.id = a.student_id AND stu.section_id = a.section_id
        JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
        JOIN teachers t ON t.id = a.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = a.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE a.teacher_id = %s AND a.section_id = %s AND a.subject_id = %s AND a.date = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s
             AND stu.school_id = g.school_id AND student_u.school_id = g.school_id""",
        (teacher_id, section_id, subject_id, today, session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )['count'] > 0
    
    return render_template('teacher/course.html',
                         course_info=course_info, students=students, assignments=assignments, materials=materials,
                         course_results=course_results,
                         attendance_marked=attendance_marked, attendance_allowed=attendance_allowed,
                         is_board_class=is_board_class,
                         teacher_id=teacher_id,
                         subject_id=subject_id, section_id=section_id, now=datetime.now())

@teacher_bp.route('/course/<int:subject_id>/<int:section_id>/save-results', methods=['POST'])
@login_required(['Teacher'])
def save_results(subject_id, section_id):
    teacher_record = get_teacher_id()
    if not teacher_record:
        abort(403)

    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    teacher_id = teacher_record['id']
    assigned_course = query(
        """SELECT st.id, g.name AS grade_name FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects s ON s.id = st.subject_id AND s.grade_id = g.id
           WHERE st.teacher_id = %s AND st.subject_id = %s AND st.section_id = %s
           AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
       (teacher_id, subject_id, section_id, school_id, school_id, school_id),
        fetch_one=True
    )
    if not assigned_course:
        abort(403)

    exam_type = request.form.get('exam_type')
    exam_date_value = request.form.get('exam_date', '')
    if exam_type not in set(INTERNAL_EXAM_TYPES):
        flash('Choose a valid exam type.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))
    if (
        exam_type == 'Final-Term'
        and grade_level_from_name(assigned_course.get('grade_name')) in {9, 10, 11, 12}
    ):
        flash(
            'Final results for classes 9–12 are entered through the Board Results Register.',
            'danger'
        )
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

    try:
        exam_date = date.fromisoformat(exam_date_value)
        total_marks = Decimal(request.form.get('total_marks', '').strip())
    except (TypeError, ValueError, InvalidOperation):
        flash('Enter a valid exam date and total marks.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

    if (not total_marks.is_finite() or total_marks <= 0 or total_marks > Decimal('999.99')
            or total_marks.as_tuple().exponent < -2):
        flash('Total marks must be between 0.01 and 999.99, with at most two decimal places.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

    try:
        student_ids = {int(value) for value in request.form.getlist('student_ids')}
    except ValueError:
        flash('The student list is invalid.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))
    if not student_ids:
        flash('No students were selected.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

    authorized_students = query(
        """SELECT stu.id FROM students stu
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE stu.section_id = %s AND stu.status = 'Active'
             AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (section_id, school_id, school_id, school_id),
        fetch=True
    ) or []
    authorized_ids = {student['id'] for student in authorized_students}
    if not student_ids.issubset(authorized_ids):
        abort(403)

    submitted_marks = {}
    for student_id in student_ids:
        raw_mark = request.form.get(f'marks_{student_id}', '').strip()
        if not raw_mark:
            continue
        try:
            mark = Decimal(raw_mark)
        except InvalidOperation:
            flash('Marks must be valid numbers.', 'danger')
            return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))
        if (not mark.is_finite() or mark < 0 or mark > total_marks
                or mark.as_tuple().exponent < -2):
            flash('Each mark must be between zero and the total marks, with at most two decimal places.', 'danger')
            return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))
        submitted_marks[student_id] = mark

    if not submitted_marks:
        flash('Enter marks for at least one student.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

    placeholders = ', '.join(['%s'] * len(submitted_marks))
    existing_results = query(
        f"""SELECT r.id, r.student_id FROM results r
            JOIN students stu ON stu.id = r.student_id
            JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
            JOIN sections sec ON sec.id = stu.section_id
            JOIN grades g ON g.id = sec.grade_id
            WHERE r.subject_id = %s AND r.exam_type = %s AND r.exam_date = %s
              AND r.student_id IN ({placeholders})
              AND stu.section_id = %s AND stu.school_id = %s AND u.school_id = %s
              AND g.school_id = %s""",
          (subject_id, exam_type, exam_date, *submitted_marks.keys(), section_id,
           school_id, school_id, school_id),
        fetch=True
    ) or []
    result_ids = {}
    for result in existing_results:
        result_ids.setdefault(result['student_id'], result['id'])

    writes = []
    for student_id, mark in submitted_marks.items():
        existing_id = result_ids.get(student_id)
        if existing_id:
            writes.append((
                """UPDATE results r
                   JOIN students stu ON stu.id = r.student_id
                   JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
                   JOIN sections sec ON sec.id = stu.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   SET r.marks_obtained = %s, r.total_marks = %s
                   WHERE r.id = %s AND r.student_id = %s AND r.subject_id = %s
                     AND stu.section_id = %s AND stu.school_id = %s AND u.school_id = %s
                     AND g.school_id = %s""",
                (mark, total_marks, existing_id, student_id, subject_id, section_id,
                 school_id, school_id, school_id)
            ))
        else:
            writes.append((
                """INSERT INTO results
                   (student_id, subject_id, exam_type, marks_obtained, total_marks, exam_date)
                   SELECT stu.id, sub.id, %s, %s, %s, %s
                   FROM students stu
                   JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
                   JOIN sections sec ON sec.id = stu.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   JOIN subjects sub ON sub.id = %s AND sub.grade_id = g.id
                                     WHERE stu.id = %s AND stu.section_id = %s
                                         AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
                                (exam_type, mark, total_marks, exam_date, subject_id, student_id, section_id,
                                 school_id, school_id, school_id)
            ))

    if not transaction(writes):
        flash('Results could not be saved. No marks were changed.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

    flash(f'Results saved for {len(submitted_marks)} student(s).', 'success')
    log_activity(
        session['user_id'],
        'SAVE_RESULTS',
        f'Saved {exam_type} results for subject {subject_id}, section {section_id}'
    )
    return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

@teacher_bp.route('/course/<int:subject_id>/<int:section_id>/save-attendance', methods=['POST'])
@login_required(['Teacher'])
def save_attendance(subject_id, section_id):
    teacher_record = get_teacher_id()
    if not teacher_record:
        return jsonify({'success': False, 'message': 'Not authorized'}), 403
    
    teacher_id = teacher_record['id']
    today = date.today()
    
    # Attendance belongs to the teacher scheduled for period one in this class today.
    assignment = _first_period_attendance_assignment(
        teacher_id, subject_id, section_id, today.strftime('%A')
    )
    
    if not assignment:
        return jsonify({
            'success': False,
            'message': 'Only the teacher scheduled for period 1 can mark attendance for this class today.'
        }), 403
    
    # Check if past date (locked)
    attendance_date = request.form.get('date', today.isoformat())
    if attendance_date != today.isoformat():
        return jsonify({'success': False, 'message': 'Cannot mark attendance for past dates'}), 400
    
    submitted_ids = request.form.getlist('student_ids')
    try:
        student_ids = {int(student_id) for student_id in submitted_ids}
    except ValueError:
        return jsonify({'success': False, 'message': 'Invalid student selection'}), 400

    authorized_students = query(
        """SELECT stu.id FROM students stu
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE stu.section_id = %s AND stu.status = 'Active'
             AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    authorized_ids = {student['id'] for student in authorized_students}
    if not student_ids.issubset(authorized_ids):
        return jsonify({'success': False, 'message': 'A selected student is outside this course'}), 403

    valid_statuses = {'Present', 'Absent', 'Late', 'Leave'}
    status_counts = {status: 0 for status in valid_statuses}
    attendance_updates = []
    for student_id in student_ids:
        status = request.form.get(f'status_{student_id}')
        half_day = request.form.get(f'half_day_{student_id}') == '1'
        note = request.form.get(f'attendance_note_{student_id}', '').strip()
        if half_day:
            status = 'Present'
        if status and status not in valid_statuses:
            return jsonify({'success': False, 'message': 'Invalid attendance status'}), 400
        if len(note) > 500 or (half_day and not note):
            return jsonify({'success': False, 'message': 'A note of up to 500 characters is required for half-day attendance'}), 400
        if status:
            status_counts[status] += 1
            attendance_updates.append((
                student_id,
                status,
                'HalfDay' if half_day else 'FullDay',
                note or None,
            ))
    for student_id, status, duration, note in attendance_updates:
        query(
            """INSERT INTO attendance
               (student_id, section_id, subject_id, teacher_id, date, status,
                attendance_duration, attendance_notes)
               SELECT stu.id, sec.id, sub.id, t.id, %s, %s, %s, %s
               FROM students stu
               JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
               JOIN sections sec ON sec.id = stu.section_id
               JOIN grades g ON g.id = sec.grade_id
               JOIN subjects sub ON sub.id = %s AND sub.grade_id = g.id
               JOIN teachers t ON t.id = %s
               JOIN users teacher_u ON teacher_u.id = t.user_id AND teacher_u.school_id = t.school_id
               JOIN subject_teachers st ON st.teacher_id = t.id AND st.section_id = sec.id AND st.subject_id = sub.id
               WHERE stu.id = %s AND sec.id = %s AND t.school_id = %s
                 AND stu.school_id = %s AND student_u.school_id = %s
                 AND teacher_u.school_id = %s AND g.school_id = %s
               ON DUPLICATE KEY UPDATE status = %s, attendance_duration = %s,
                   attendance_notes = %s, marked_at = NOW()""",
            (attendance_date, status, duration, note, subject_id, teacher_id, student_id, section_id,
             session['school_id'], session['school_id'], session['school_id'],
             session['school_id'], session['school_id'], status, duration, note)
        )
    
    flash('Attendance saved successfully.', 'success')
    log_activity(
        session['user_id'],
        'SAVE_ATTENDANCE',
        _attendance_audit_details(subject_id, section_id, attendance_date, status_counts)
    )
    return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

@teacher_bp.route('/course/<int:subject_id>/<int:section_id>/create-assignment', methods=['POST'])
@login_required(['Teacher'])
def create_assignment(subject_id, section_id):
    teacher_record = get_teacher_id()
    if not teacher_record:
        return redirect(url_for('auth.logout'))
    
    teacher_id = teacher_record['id']

    course_assignment = query(
        """SELECT st.id FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects s ON s.id = st.subject_id AND s.grade_id = g.id
           WHERE st.teacher_id = %s AND st.subject_id = %s AND st.section_id = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (teacher_id, subject_id, section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    if not course_assignment:
        abort(403)

    title = request.form.get('title', '').strip()
    instructions = request.form.get('instructions', '')
    due_date = request.form.get('due_date')
    total_marks = request.form.get('total_marks', 100)
    requested_section_ids = request.form.getlist('section_ids')
    try:
        section_ids = {int(value) for value in requested_section_ids}
    except ValueError:
        flash('Choose valid course sections.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

    authorized_sections = query(
        """SELECT st.section_id FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects s ON s.id = st.subject_id AND s.grade_id = g.id
           WHERE st.teacher_id = %s AND st.subject_id = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (teacher_id, subject_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    authorized_section_ids = {row['section_id'] for row in authorized_sections}
    if not section_ids or section_id not in section_ids or not section_ids.issubset(authorized_section_ids):
        flash('Assignments can only be shared with sections assigned to you for this subject.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))
    
    if not title or not due_date:
        flash('Title and due date are required.', 'danger')
        return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))
    
    assignment_id = query(
        """INSERT INTO assignments (title, instructions, subject_id, teacher_id, due_date, total_marks)
           SELECT %s, %s, sub.id, t.id, %s, %s
           FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN subjects sub ON sub.id = %s
           JOIN grades g ON g.id = sub.grade_id AND g.school_id = t.school_id
           JOIN sections sec ON sec.id = %s AND sec.grade_id = g.id
           JOIN subject_teachers st ON st.teacher_id = t.id AND st.subject_id = sub.id AND st.section_id = sec.id
           WHERE t.id = %s AND t.school_id = %s AND u.school_id = %s""",
        (title, instructions, due_date, total_marks, subject_id, section_id,
         teacher_id, session['school_id'], session['school_id'])
    )
    
    if assignment_id:
        for sec_id in section_ids:
            query(
                """INSERT IGNORE INTO assignment_sections (assignment_id, section_id)
                   SELECT a.id, sec.id
                   FROM assignments a
                   JOIN teachers t ON t.id = a.teacher_id
                   JOIN sections sec ON sec.id = %s
                   JOIN grades g ON g.id = sec.grade_id
                   JOIN subjects sub ON sub.id = a.subject_id AND sub.grade_id = g.id
                   JOIN subject_teachers st ON st.teacher_id = t.id AND st.subject_id = sub.id AND st.section_id = sec.id
                   WHERE a.id = %s AND a.teacher_id = %s AND t.school_id = %s AND g.school_id = %s""",
                (sec_id, assignment_id, teacher_id, session['school_id'], session['school_id'])
            )
        
        # Notify students
        students = query(
            f"""SELECT DISTINCT stu.user_id FROM students stu
               JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
               JOIN sections sec ON sec.id = stu.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE stu.section_id IN ({','.join(['%s'] * len(section_ids))}) AND stu.status = 'Active'
                 AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
            (*tuple(section_ids), session['school_id'], session['school_id'], session['school_id']),
            fetch=True
        )
        for student in students:
            query(
                """INSERT INTO notifications (user_id, message, type, link)
                   SELECT u.id, %s, %s, %s FROM users u
                   WHERE u.id = %s AND u.school_id = %s""",
                (f'New assignment: {title} for {subject_id}', 'info',
                 url_for('student.assignments'), student['user_id'], session['school_id'])
            )
        
        flash('Assignment created successfully.', 'success'),
        log_activity(session['user_id'], 'CREATE_ASSIGNMENT', f'Created assignment: {title}'),
    else:
        flash('Failed to create assignment.', 'danger')

    return redirect(url_for('teacher.course', subject_id=subject_id, section_id=section_id))

@teacher_bp.route('/course/<int:subject_id>/<int:section_id>/upload-material', methods=['POST'])
@login_required(['Teacher'])
def upload_material(subject_id, section_id):
    teacher_record = get_teacher_id()
    if not teacher_record:
        return jsonify({'success': False, 'message': 'Not authorized'}), 403
    
    teacher_id = teacher_record['id']
    
    # Check assignment exists
    assignment = query(
        """SELECT st.* FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects s ON s.id = st.subject_id AND s.grade_id = g.id
           WHERE st.teacher_id = %s AND st.subject_id = %s AND st.section_id = %s
             AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (teacher_id, subject_id, section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    if not assignment:
        return jsonify({'success': False, 'message': 'Not assigned to this course'}), 403
    
    # Handle file upload
    title = request.form.get('title', '').strip()
    description = request.form.get('description', '').strip()
    material_type = request.form.get('material_type', 'PDF')
    external_url = request.form.get('external_url', '').strip()
    file = request.files.get('file')

    if not title:
        return jsonify({'success': False, 'message': 'A title is required'}), 400
    if not (file and file.filename) and not external_url:
        return jsonify({'success': False, 'message': 'Choose a file or enter an external URL'}), 400
    if external_url and not (file and file.filename) and not external_url.startswith(('http://', 'https://')):
        return jsonify({'success': False, 'message': 'External URLs must start with http:// or https://'}), 400
    
    file_path = None
    if file and file.filename:
        try:
            filename = save_validated_upload(
                file,
                current_app.config.get(
                    'PRIVATE_MATERIALS_FOLDER',
                    os.path.join(current_app.instance_path, 'course_materials')
                ),
                {'pdf', 'docx', 'png', 'jpg', 'jpeg'},
                Config.MAX_CONTENT_LENGTH
            )
        except UploadValidationError as error:
            return jsonify({'success': False, 'message': str(error)}), 400
        except OSError:
            current_app.logger.exception('Unable to store course material for teacher %s', teacher_id)
            return jsonify({'success': False, 'message': 'Unable to store the uploaded file'}), 500
        file_path = f'private/course_materials/{filename}'
        external_url = ''
    
    # Use URL if no file uploaded
    if not file_path and external_url:
        file_path = external_url
    
    # Insert into course_materials
    material_id = query(
        """INSERT INTO course_materials (teacher_id, subject_id, section_id, title, description, material_type, file_path, external_url)
           SELECT t.id, sub.id, sec.id, %s, %s, %s, %s, %s
           FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           JOIN sections sec ON sec.id = %s
           JOIN grades g ON g.id = sec.grade_id AND g.school_id = t.school_id
           JOIN subjects sub ON sub.id = %s AND sub.grade_id = g.id
           JOIN subject_teachers st ON st.teacher_id = t.id AND st.section_id = sec.id AND st.subject_id = sub.id
           WHERE t.id = %s AND t.school_id = %s AND u.school_id = %s""",
        (title, description, material_type, file_path, external_url or None,
         section_id, subject_id, teacher_id, session['school_id'], session['school_id'])
    )
    
    if not material_id:
        return jsonify({'success': False, 'message': 'Failed to save material'}), 500
    
    summary = ''
    material_text = extract_material_text(file_path)
    if material_text:
        summary_result = call_ai(
            f"""Summarize this teacher-uploaded course material for students.
Give a simple explanation, key points, and one practice question.
Use only the source text below and do not invent facts.

Title: {title}
Subject: {subject_id}
Source text:
{material_text}""",
            max_tokens=900
        )
        if summary_result['success']:
            summary = summary_result['text']
            query(
                """UPDATE course_materials cm
                   JOIN teachers t ON t.id = cm.teacher_id
                   JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
                   SET cm.ai_summary = %s
                   WHERE cm.id = %s AND t.id = %s AND t.school_id = %s AND u.school_id = %s""",
                (summary, material_id, teacher_id, session['school_id'], session['school_id'])
            )
    
    # Notify all students in section about new material
    students = query(
        """SELECT stu.user_id FROM students stu
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE stu.section_id = %s AND stu.status = 'Active'
             AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
        (section_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    )
    for student in students:
        query(
            """INSERT INTO notifications (user_id, message, type, link)
               SELECT u.id, %s, %s, %s FROM users u
               WHERE u.id = %s AND u.school_id = %s""",
            (f'New material uploaded: {title}', 'info',
             url_for('teacher.course', subject_id=subject_id, section_id=section_id),
             student['user_id'], session['school_id'])
        )
    
    material_url = external_url or url_for('teacher.material_file', material_id=material_id)
    return jsonify({
        'success': True,
        'message': 'Material uploaded successfully',
        'material': {
            'id': material_id,
            'title': title,
            'description': description,
            'material_type': material_type,
            'url': material_url
        }
    })


def _material_upload_path(file_path):
    if not file_path:
        return None

    if file_path.startswith('private/course_materials/'):
        filename = file_path.removeprefix('private/course_materials/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        upload_root = Path(current_app.config.get(
            'PRIVATE_MATERIALS_FOLDER',
            os.path.join(current_app.instance_path, 'course_materials')
        )).resolve()
    elif file_path.startswith('uploads/materials/'):
        filename = file_path.removeprefix('uploads/materials/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        upload_root = (Path(current_app.static_folder) / 'uploads' / 'materials').resolve()
    else:
        return None

    candidate = (upload_root / filename).resolve()
    try:
        candidate.relative_to(upload_root)
    except ValueError:
        return None
    return candidate if candidate.is_file() else None


@teacher_bp.route('/material-file/<int:material_id>')
@login_required()
def material_file(material_id):
    material = query(
        """SELECT cm.id, cm.teacher_id, cm.subject_id, cm.section_id, cm.file_path
           FROM course_materials cm
           JOIN teachers owner_t ON owner_t.id = cm.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           JOIN sections sec ON sec.id = cm.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects sub ON sub.id = cm.subject_id AND sub.grade_id = g.id
           WHERE cm.id = %s AND owner_t.school_id = %s
             AND owner_u.school_id = %s AND g.school_id = %s""",
        (material_id, session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )
    if not material:
        abort(404, description='This course material is no longer available. Ask your teacher to upload it again.')

    user_type = session.get('user_type')
    if user_type == 'Teacher':
        teacher_record = get_teacher_id()
        if not teacher_record or teacher_record['id'] != material['teacher_id']:
            abort(404)
        assigned_course = query(
            """SELECT st.id FROM subject_teachers st
               JOIN teachers t ON t.id = st.teacher_id
               JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
               JOIN sections sec ON sec.id = st.section_id
               JOIN grades g ON g.id = sec.grade_id
               JOIN subjects sub ON sub.id = st.subject_id AND sub.grade_id = g.id
               WHERE st.teacher_id = %s AND st.subject_id = %s AND st.section_id = %s
                 AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
            (teacher_record['id'], material['subject_id'], material['section_id'],
             session['school_id'], session['school_id'], session['school_id']),
            fetch_one=True
        )
        if not assigned_course:
            abort(404)
    elif user_type == 'Student':
        student = query(
            """SELECT stu.id FROM students stu
               JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
               JOIN sections sec ON sec.id = stu.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE stu.user_id = %s AND stu.section_id = %s AND stu.status = 'Active'
                 AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s""",
            (session['user_id'], material['section_id'], session['school_id'],
             session['school_id'], session['school_id']),
            fetch_one=True
        )
        if not student:
            abort(404)
    else:
        abort(404)

    file_path = _material_upload_path(material['file_path'])
    if not file_path:
        abort(404, description='This course material is no longer available. Ask your teacher to upload it again.')

    return send_file(
        file_path,
        as_attachment=request.args.get('download') == '1',
        download_name=file_path.name
    )

@teacher_bp.route('/pending-grading')
@login_required(['Teacher'])
def pending_grading():
    teacher_record = get_teacher_id()
    if not teacher_record:
        return redirect(url_for('auth.logout'))

    teacher_id = teacher_record['id']
    pending_assignments = query(
        """SELECT a.id, a.title, a.due_date, s.subject_name,
                  sec.id as section_id, sec.name as section_name, g.name as grade_name,
                  COUNT(sub.id) as pending_count
           FROM submissions sub
           JOIN assignments a ON sub.assignment_id = a.id
           JOIN subjects s ON s.id = a.subject_id
           JOIN assignment_sections acs ON acs.assignment_id = a.id
           JOIN sections sec ON sec.id = acs.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN students stu ON stu.id = sub.student_id
           JOIN users student_u ON student_u.id = stu.user_id
           JOIN teachers owner_t ON owner_t.id = a.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id
           JOIN subject_teachers st ON st.teacher_id = a.teacher_id
               AND st.subject_id = a.subject_id AND st.section_id = acs.section_id
           WHERE a.teacher_id = %s AND sub.marks_obtained IS NULL
             AND owner_t.school_id = %s AND owner_u.school_id = %s
             AND stu.school_id = %s AND student_u.school_id = %s
             AND g.school_id = %s AND g.id = s.grade_id
           GROUP BY a.id, a.title, a.due_date, s.subject_name,
                    sec.id, sec.name, g.name
           ORDER BY a.due_date DESC, s.subject_name, sec.name""",
        (teacher_id, session['school_id'], session['school_id'], session['school_id'],
         session['school_id'], session['school_id']),
        fetch=True
    ) or []

    return render_template(
        'teacher/pending_grading.html',
        pending_assignments=pending_assignments
    )

@teacher_bp.route('/attendance', methods=['GET', 'POST'])
@login_required(['Teacher'])
def attendance():
    teacher_record = get_teacher_id()
    if not teacher_record:
        return redirect(url_for('auth.logout'))

    teacher_id = teacher_record['id']
    today = date.today()
    selected_date = request.args.get('date') or request.form.get('date') or today.isoformat()
    try:
        selected_date_value = date.fromisoformat(selected_date)
    except (TypeError, ValueError):
        abort(400)
    selected_date = selected_date_value.isoformat()
    if selected_date_value > today:
        flash('Attendance cannot be viewed or marked for a future date.', 'warning')
        return redirect(url_for('teacher.attendance'))
    attendance_day = selected_date_value.strftime('%A')

    # Only this day's first-period courses may be used to take attendance.
    assigned_courses = query(
        """SELECT DISTINCT st.subject_id, st.section_id, sec.grade_id,
                  sec.name AS section_name, g.name AS grade_name,
                  sub.subject_name
           FROM subject_teachers st
           JOIN timetable tt
             ON tt.teacher_id = st.teacher_id
            AND tt.subject_id = st.subject_id
            AND tt.section_id = st.section_id
            AND tt.day = %s AND tt.period = 1
           JOIN sections sec ON sec.id = st.section_id
           JOIN subjects sub ON sub.id = st.subject_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = sub.grade_id
           JOIN teachers t ON t.id = st.teacher_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE st.teacher_id = %s AND t.school_id = %s
             AND u.school_id = %s AND g.school_id = %s
           ORDER BY sec.grade_id, sec.name, sub.subject_name""",
        (attendance_day, teacher_id, session['school_id'], session['school_id'], session['school_id']),
        fetch=True
    ) or []
    course_lookup = {
        (course['subject_id'], course['section_id']): course
        for course in assigned_courses
    }
    course_groups = []
    for course in assigned_courses:
        if (not course_groups
                or course_groups[-1]['grade_name'] != course['grade_name']
                or course_groups[-1]['section_name'] != course['section_name']):
            course_groups.append({
                'grade_name': course['grade_name'],
                'section_name': course['section_name'],
                'courses': []
            })
        course_groups[-1]['courses'].append(course)

    # The course picker submits a single "subject_id:section_id" value.
    selected_course = (
        request.args.get('course') or request.form.get('course') or ''
    ).strip()
    selected_grade = request.args.get('grade_id', type=int) or request.form.get('grade_id', type=int)
    selected_section = request.args.get('section_id', type=int) or request.form.get('section_id', type=int)
    selected_subject = request.args.get('subject_id', type=int) or request.form.get('subject_id', type=int)
    selected_course_info = None

    if selected_course:
        try:
            course_subject_id, course_section_id = (
                int(part) for part in selected_course.split(':', 1)
            )
        except (TypeError, ValueError):
            abort(400)
        selected_course_info = course_lookup.get((course_subject_id, course_section_id))
        if not selected_course_info:
            abort(403)
    elif selected_subject or selected_section or selected_grade:
        # Backwards-compatible links (e.g. from a course page) still must match
        # a course that is actually assigned to this teacher.
        if not (selected_subject and selected_section):
            abort(403)
        selected_course_info = course_lookup.get((selected_subject, selected_section))
        if not selected_course_info:
            abort(403)

    if selected_course_info:
        selected_grade = selected_course_info['grade_id']
        selected_section = selected_course_info['section_id']
        selected_subject = selected_course_info['subject_id']

    students = []
    attendance_by_student = {}
    attendance_details_by_student = {}
    attendance_marked = False

    if selected_course_info:
        students = query(
            """SELECT stu.* FROM students stu
               JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
               JOIN sections sec ON sec.id = stu.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE stu.section_id = %s AND stu.status = 'Active'
                 AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s
               ORDER BY stu.roll_number""",
            (selected_section, session['school_id'], session['school_id'], session['school_id']),
            fetch=True
        )

        attendance_records = query(
            """SELECT a.student_id, a.status, a.attendance_duration, a.attendance_notes
               FROM attendance a
               JOIN students stu ON stu.id = a.student_id AND stu.section_id = a.section_id
               JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
               JOIN teachers t ON t.id = a.teacher_id
               JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
               JOIN sections sec ON sec.id = a.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE a.teacher_id = %s AND a.section_id = %s AND a.subject_id = %s AND a.date = %s
                     AND t.school_id = %s AND u.school_id = %s AND g.school_id = %s
                     AND stu.school_id = g.school_id AND student_u.school_id = g.school_id""",
            (teacher_id, selected_section, selected_subject, selected_date,
             session['school_id'], session['school_id'], session['school_id']),
            fetch=True
        )
        attendance_by_student = {
            record['student_id']: record['status']
            for record in attendance_records or []
        }
        attendance_details_by_student = {
            record['student_id']: record
            for record in attendance_records or []
        }
        attendance_marked = bool(attendance_by_student)

        if request.method == 'POST' and 'save_attendance' in request.form:
            if selected_date != today.isoformat():
                flash('Cannot mark attendance for past dates.', 'danger')
            else:
                valid_statuses = {'Present', 'Absent', 'Late', 'Leave'}
                submitted_statuses = []
                attendance_updates = []
                for student in students:
                    student_id = student['id']
                    status = request.form.get(f'status_{student_id}')
                    half_day = request.form.get(f'half_day_{student_id}') == '1'
                    note = request.form.get(f'attendance_note_{student_id}', '').strip()
                    if half_day:
                        status = 'Present'
                    if len(note) > 500 or (half_day and not note):
                        flash('A note of up to 500 characters is required for half-day attendance.', 'danger')
                        return redirect(url_for(
                            'teacher.attendance',
                            course=f'{selected_subject}:{selected_section}',
                            date=selected_date
                        ))
                    submitted_statuses.append(status)
                    attendance_updates.append((student_id, status, half_day, note))
                if any(status and status not in valid_statuses for status in submitted_statuses):
                    abort(400)
                status_counts = {status: 0 for status in valid_statuses}
                for student_id, status, half_day, note in attendance_updates:
                    if status:
                        status_counts[status] += 1
                        query(
                            """INSERT INTO attendance
                               (student_id, section_id, subject_id, teacher_id, date, status,
                                attendance_duration, attendance_notes)
                               SELECT stu.id, sec.id, sub.id, t.id, %s, %s, %s, %s
                               FROM students stu
                               JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
                               JOIN sections sec ON sec.id = stu.section_id
                               JOIN grades g ON g.id = sec.grade_id
                               JOIN subjects sub ON sub.id = %s AND sub.grade_id = g.id
                               JOIN teachers t ON t.id = %s
                               JOIN users teacher_u ON teacher_u.id = t.user_id AND teacher_u.school_id = t.school_id
                               JOIN subject_teachers st ON st.teacher_id = t.id AND st.section_id = sec.id AND st.subject_id = sub.id
                               WHERE stu.id = %s AND sec.id = %s AND t.school_id = %s
                                 AND stu.school_id = %s AND student_u.school_id = %s
                                 AND teacher_u.school_id = %s AND g.school_id = %s
                               ON DUPLICATE KEY UPDATE status = %s, attendance_duration = %s,
                                   attendance_notes = %s, marked_at = NOW()""",
                            (selected_date, status, 'HalfDay' if half_day else 'FullDay', note or None,
                             selected_subject, teacher_id, student_id,
                             selected_section, session['school_id'], session['school_id'],
                             session['school_id'], session['school_id'], session['school_id'],
                             status, 'HalfDay' if half_day else 'FullDay', note or None)
                        )
                flash('Attendance saved successfully.', 'success')
                log_activity(
                    session['user_id'],
                    'SAVE_ATTENDANCE_FULL',
                    _attendance_audit_details(
                        selected_subject, selected_section, selected_date, status_counts
                    )
                )
                return redirect(url_for(
                    'teacher.attendance',
                    course=f'{selected_subject}:{selected_section}',
                    date=selected_date
                ))
    elif request.method == 'POST' and 'save_attendance' in request.form:
        abort(403)

    return render_template('teacher/attendance.html',
                         assigned_courses=assigned_courses,
                         course_groups=course_groups,
                         selected_course_info=selected_course_info,
                         students=students,
                         selected_grade=selected_grade, selected_section=selected_section,
                         selected_subject=selected_subject, selected_date=selected_date,
                         attendance_marked=attendance_marked,
                         attendance_by_student=attendance_by_student,
                         attendance_details_by_student=attendance_details_by_student,
                         today=today.isoformat())

@teacher_bp.route('/submissions/<int:assignment_id>')
@login_required(['Teacher'])
def submissions(assignment_id):
    teacher_record = get_teacher_id()
    if not teacher_record:
        return redirect(url_for('auth.logout'))

    teacher_id = teacher_record['id']

    requested_section_id = request.args.get('section_id', type=int)
    assignment = query(
        """SELECT a.*, s.subject_name, sec.name as section_name, g.name as grade_name,
                  sec.id as section_id
           FROM assignments a
           JOIN subjects s ON a.subject_id = s.id
           JOIN assignment_sections acs ON a.id = acs.assignment_id
           JOIN sections sec ON acs.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id
           JOIN teachers owner_t ON owner_t.id = a.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           JOIN subject_teachers st ON st.subject_id = a.subject_id
               AND st.section_id = sec.id AND st.teacher_id = a.teacher_id
           WHERE a.id = %s AND a.teacher_id = %s
             AND (%s IS NULL OR sec.id = %s)
             AND owner_t.school_id = %s AND owner_u.school_id = %s AND g.school_id = %s
             AND g.id = s.grade_id
           ORDER BY sec.id
           LIMIT 1""",
        (assignment_id, teacher_id, requested_section_id, requested_section_id,
         session['school_id'], session['school_id'], session['school_id']),
        fetch_one=True
    )

    if not assignment:
        flash('Assignment not found.', 'danger')
        return redirect(url_for('teacher.dashboard'))

    students_list = query(
        """SELECT stu.id as student_id, stu.name as student_name, stu.roll_number,
                  stu.student_system_id, sub.id as submission_id, sub.file_path,
                  sub.text_response, sub.submitted_at, sub.marks_obtained, sub.feedback
           FROM students stu
           JOIN users u ON u.id = stu.user_id AND u.school_id = stu.school_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades g ON g.id = sec.grade_id
           LEFT JOIN submissions sub ON sub.id = (
               SELECT sub2.id FROM submissions sub2
               WHERE sub2.assignment_id = %s AND sub2.student_id = stu.id
               ORDER BY sub2.submitted_at DESC, sub2.id DESC
               LIMIT 1
           )
           WHERE stu.section_id = %s AND stu.status = 'Active'
             AND stu.school_id = %s AND u.school_id = %s AND g.school_id = %s
           ORDER BY stu.roll_number, stu.name""",
        (assignment_id, assignment['section_id'], session['school_id'],
         session['school_id'], session['school_id']),
        fetch=True
    )

    submitted_count = 0
    late_count = 0
    for student in students_list:
        submission = student['submission_id'] is not None
        student['status'] = 'Not Submitted'
        student['file_available'] = False
        if submission:
            submitted_count += 1
            is_late = student['submitted_at'] is not None and student['submitted_at'] > assignment['due_date']
            student['status'] = 'Late' if is_late else 'Submitted'
            late_count += int(is_late)
            student['file_available'] = bool(_submission_upload_path(student['file_path']))

    return render_template(
        'teacher/submissions.html',
        assignment=assignment,
        submissions=students_list,
        total_students=len(students_list),
        submitted_count=submitted_count,
        pending_count=len(students_list) - submitted_count,
        late_count=late_count
    )


def _submission_upload_path(file_path):
    if not file_path:
        return None

    if file_path.startswith('private/submissions/'):
        filename = file_path.removeprefix('private/submissions/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        upload_root = Path(current_app.config.get(
            'PRIVATE_SUBMISSIONS_FOLDER',
            os.path.join(current_app.instance_path, 'submissions')
        )).resolve()
        candidate = (upload_root / filename).resolve()
    elif file_path.startswith('uploads/submissions/'):
        filename = file_path.removeprefix('uploads/submissions/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        upload_root = (Path(current_app.static_folder) / 'uploads' / 'submissions').resolve()
        candidate = (upload_root / filename).resolve()
    else:
        return None

    try:
        candidate.relative_to(upload_root)
    except ValueError:
        return None
    return candidate if candidate.is_file() else None


@teacher_bp.route('/submission-file/<int:submission_id>')
@login_required(['Teacher'])
def submission_file(submission_id):
    teacher_record = get_teacher_id()
    if not teacher_record:
        abort(404)

    submission = query(
        """SELECT sub.file_path
           FROM submissions sub
           JOIN assignments a ON a.id = sub.assignment_id
           JOIN students stu ON stu.id = sub.student_id
           JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
           JOIN assignment_sections acs ON acs.assignment_id = a.id
               AND acs.section_id = stu.section_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN teachers owner_t ON owner_t.id = a.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           JOIN subject_teachers st ON st.subject_id = a.subject_id
               AND st.section_id = stu.section_id AND st.teacher_id = a.teacher_id
           WHERE sub.id = %s AND a.teacher_id = %s AND st.teacher_id = %s
             AND owner_t.school_id = %s AND owner_u.school_id = %s
             AND stu.school_id = %s AND student_u.school_id = %s AND g.school_id = %s
           LIMIT 1""",
        (submission_id, teacher_record['id'], teacher_record['id'],
         session['school_id'], session['school_id'], session['school_id'],
         session['school_id'], session['school_id']),
        fetch_one=True
    )
    file_path = _submission_upload_path(submission['file_path']) if submission else None
    if not file_path:
        abort(404, description='This submission file is no longer available. Ask the student to submit it again.')

    return send_file(
        file_path,
        as_attachment=request.args.get('download') == '1',
        download_name=file_path.name
    )


@teacher_bp.route('/leave-requests')
@login_required(['Teacher'])
def leave_requests():
    teacher_record = get_teacher_id()
    if not teacher_record:
        return redirect(url_for('auth.logout'))

    teacher_id = teacher_record['id']
    applications = query(
        """SELECT la.*, s.name AS student_name, s.section_id,
                  sec.name AS section_name, g.name AS grade_name
           FROM leave_applications la
           JOIN students s ON la.student_id = s.id
           JOIN users student_u ON student_u.id = s.user_id AND student_u.school_id = s.school_id
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           JOIN teachers owner_t ON owner_t.id = %s
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           WHERE la.status = 'Approved'
             AND s.school_id = %s AND student_u.school_id = %s
             AND owner_t.school_id = %s AND owner_u.school_id = %s
             AND (g.school_id = %s OR g.id IS NULL)
             AND EXISTS (
                 SELECT 1 FROM subject_teachers st
                 WHERE st.teacher_id = %s AND st.section_id = s.section_id
             )
           ORDER BY la.created_at DESC""",
        (teacher_id, session['school_id'], session['school_id'],
         session['school_id'], session['school_id'], session['school_id'], teacher_id),
        fetch=True
    ) or []
    applications = [
        application for application in applications
        if teacher_is_first_period_for_leave(
            teacher_id,
            application['section_id'],
            application['from_date'],
            application['to_date'],
            session['school_id']
        )
    ]
    return render_template('teacher/leave_requests.html', applications=applications)


@teacher_bp.route('/my-leave', methods=['GET', 'POST'])
@login_required(['Teacher'])
def my_leave():
    school_id = session.get('school_id')
    teacher = get_teacher_id()
    if school_id is None or not teacher:
        abort(403)
    if request.method == 'POST':
        try:
            leave_date = date.fromisoformat(request.form.get('leave_date', ''))
        except ValueError:
            flash('Choose a valid leave date.', 'danger')
            return redirect(url_for('teacher.my_leave'))
        leave_type = request.form.get('leave_type')
        reason = request.form.get('reason', '').strip()
        if leave_date < date.today():
            flash('Leave requests must be submitted before the leave date.', 'danger')
            return redirect(url_for('teacher.my_leave'))
        if leave_date.weekday() == 6:
            flash('Leave requests cannot be submitted for Sundays.', 'danger')
            return redirect(url_for('teacher.my_leave'))
        if leave_type not in {'FullDay', 'HalfDay'} or not reason:
            flash('Choose a leave duration and provide a reason.', 'danger')
            return redirect(url_for('teacher.my_leave'))
        duplicate = query(
            """SELECT id FROM teacher_leave_requests
               WHERE teacher_id = %s AND leave_date = %s AND school_id = %s""",
            (teacher['id'], leave_date, school_id),
            fetch_one=True
        )
        if duplicate:
            flash('A leave request already exists for that date.', 'warning')
            return redirect(url_for('teacher.my_leave'))
        leave_id = transaction_with_insert_id([(
            """INSERT INTO teacher_leave_requests
               (school_id, teacher_id, leave_date, leave_type, reason)
               SELECT t.school_id, t.id, %s, %s, %s
               FROM teachers t JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
               WHERE t.id = %s AND t.user_id = %s AND t.school_id = %s
                 AND u.school_id = %s""",
            (leave_date, leave_type, reason, teacher['id'], session['user_id'], school_id, school_id)
        )], require_affected_rows=True)
        if not leave_id:
            flash('Leave request could not be saved. Check the application log for a database error.', 'danger')
            return redirect(url_for('teacher.my_leave'))
        log_activity(session['user_id'], 'TEACHER_LEAVE_SUBMITTED',
                     f'Submitted leave request {leave_id} for {leave_date}', school_id=school_id)
        finance_users = query(
            """SELECT DISTINCT u.id FROM users u
               WHERE u.school_id = %s AND u.is_active = 1
                 AND (u.user_type = 'Finance' OR EXISTS (
                     SELECT 1 FROM user_roles ur
                     WHERE ur.user_id = u.id AND ur.school_id = u.school_id
                       AND ur.user_type = 'Finance'
                 ))""",
            (school_id,),
            fetch=True
        ) or []
        for finance_user in finance_users:
            query(
                """INSERT INTO notifications (user_id, message, type, link)
                   SELECT u.id, %s, 'info', %s FROM users u
                   WHERE u.id = %s AND u.school_id = %s""",
                (
                    f'{teacher["name"]} submitted a teacher leave request for {leave_date}.',
                    url_for('finance.teacher_leave_requests'),
                    finance_user['id'],
                    school_id
                )
            )
        flash('Leave request submitted to Finance.', 'success')
        return redirect(url_for('teacher.my_leave'))

    payroll_profile = query(
        """SELECT employment_type, annual_leave_days
           FROM teacher_payroll_profiles
           WHERE teacher_id = %s AND school_id = %s""",
        (teacher['id'], school_id),
        fetch_one=True
    )
    if payroll_profile and payroll_profile.get('annual_leave_days') is not None:
        default_allowance = payroll_profile['annual_leave_days']
    else:
        leave_policy = load_school_leave_policy(school_id, query_fn=query)
        default_allowance = (
            leave_policy['contract_teacher_annual_days']
            if payroll_profile and payroll_profile.get('employment_type') == 'Contract'
            else leave_policy['permanent_teacher_annual_days']
        )
    leave_allowance = (
        payroll_profile['annual_leave_days']
        if payroll_profile and payroll_profile.get('annual_leave_days') is not None
        else default_allowance
    )
    leave_year = date.today().year
    leave_rows = query(
        """SELECT leave_date, leave_type, status, review_note
           FROM teacher_leave_requests
           WHERE teacher_id = %s AND school_id = %s
             AND leave_date >= %s AND leave_date <= %s
           ORDER BY leave_date DESC""",
        (teacher['id'], school_id, date(leave_year, 1, 1), date(leave_year, 12, 31)),
        fetch=True
    ) or []
    attendance_rows = query(
        """SELECT date, status FROM teacher_attendance
           WHERE teacher_id = %s AND date >= %s AND date <= %s""",
        (teacher['id'], date(leave_year, 1, 1), date(leave_year, 12, 31)),
        fetch=True
    ) or []
    approved_leave_by_date = {
        row['leave_date']: row
        for row in leave_rows
        if row['status'] == 'Approved'
    }
    attendance_by_date = {row['date']: row['status'] for row in attendance_rows}
    leave_days_used = 0
    for leave_date in set(approved_leave_by_date) | set(attendance_by_date):
        attendance_status = attendance_by_date.get(leave_date)
        approved_leave = approved_leave_by_date.get(leave_date)
        if attendance_status == 'Present':
            continue
        if attendance_status == 'Absent':
            leave_days_used += 1
        elif attendance_status == 'Leave':
            leave_days_used += (
                0.5
                if approved_leave and approved_leave['leave_type'] == 'HalfDay'
                else 1
            )
        elif approved_leave:
            leave_days_used += 0.5 if approved_leave['leave_type'] == 'HalfDay' else 1
    return render_template(
        'teacher/my_leave.html',
        leave_requests=leave_rows,
        leave_allowance=leave_allowance,
        leave_days_used=leave_days_used,
        leave_year=leave_year,
        today=date.today().isoformat()
    )


@teacher_bp.route('/my-leave/submit', methods=['POST'])
@login_required(['Teacher'])
def submit_my_leave():
    return my_leave()


@teacher_bp.route('/my-salary')
@login_required(['Teacher'])
def my_salary():
    school_id = session.get('school_id')
    teacher = get_teacher_id()
    if school_id is None or not teacher:
        abort(403)
    salary_items = query(
        """SELECT pi.*, t.name AS teacher_name, pr.month_year, pr.created_at
           FROM payroll_items pi
           JOIN payroll_runs pr ON pr.id = pi.payroll_run_id
           JOIN teachers t ON t.id = pi.teacher_id AND t.school_id = pr.school_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE pi.teacher_id = %s AND t.user_id = %s
             AND t.school_id = %s AND pr.school_id = %s
           ORDER BY pr.month_year DESC, pr.created_at DESC""",
        (teacher['id'], session['user_id'], school_id, school_id),
        fetch=True
    ) or []
    return render_template('teacher/my_salary.html', salary_items=salary_items)


@teacher_bp.route('/my-salary/<month_year>')
@login_required(['Teacher'])
def my_salary_slip(month_year):
    school_id = session.get('school_id')
    teacher = get_teacher_id()
    if school_id is None or not teacher:
        abort(403)
    try:
        month_date = date.fromisoformat(f'{month_year}-01')
    except ValueError:
        abort(404)
    if month_date.strftime('%Y-%m') != month_year:
        abort(404)
    payroll_item = query(
        """SELECT pi.*, t.name AS teacher_name, pr.month_year, pr.created_at
           FROM payroll_items pi
           JOIN payroll_runs pr ON pr.id = pi.payroll_run_id
           JOIN teachers t ON t.id = pi.teacher_id AND t.school_id = pr.school_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE pi.teacher_id = %s AND t.user_id = %s AND pr.month_year = %s
             AND t.school_id = %s AND pr.school_id = %s""",
        (teacher['id'], session['user_id'], month_year, school_id, school_id),
        fetch_one=True
    )
    if not payroll_item:
        abort(404)
    return render_template(
        'finance/salary_slip.html',
        payroll_item=payroll_item,
        is_teacher_view=True,
        deduction_labels={
            'PerDay': 'Per day',
            'PerHalfDay': 'Per half day',
            'PerClass': 'Per class',
        }
    )


@teacher_bp.route('/leave-requests/respond', methods=['POST'])
@login_required(['Teacher'])
def respond_leave_request():
    flash('Student leave decisions are handled by the Faculty Advisor or Principal.', 'info')
    return redirect(url_for('teacher.leave_requests'))


@teacher_bp.route('/grade-submission', methods=['POST'])
@login_required(['Teacher'])
def grade_submission():
    submission_id = request.form.get('submission_id', type=int)
    marks = request.form.get('marks', type=float)
    feedback = request.form.get('feedback', '').strip()
    teacher_record = get_teacher_id()
    if not teacher_record or submission_id is None or marks is None:
        flash('A valid mark is required.', 'danger')
        return redirect(request.referrer or url_for('teacher.dashboard'))

    submission = query(
        """SELECT a.id as assignment_id, a.total_marks, stu.section_id
           FROM submissions sub
           JOIN assignments a ON a.id = sub.assignment_id
           JOIN students stu ON stu.id = sub.student_id
           JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
           JOIN assignment_sections acs ON acs.assignment_id = a.id
               AND acs.section_id = stu.section_id
           JOIN sections sec ON sec.id = stu.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN teachers owner_t ON owner_t.id = a.teacher_id
           JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
           JOIN subject_teachers st ON st.subject_id = a.subject_id
               AND st.section_id = stu.section_id AND st.teacher_id = a.teacher_id
           WHERE sub.id = %s AND a.teacher_id = %s AND st.teacher_id = %s
             AND stu.school_id = %s AND student_u.school_id = %s
             AND owner_t.school_id = %s AND owner_u.school_id = %s AND g.school_id = %s
           LIMIT 1""",
        (submission_id, teacher_record['id'], teacher_record['id'],
         session['school_id'], session['school_id'], session['school_id'],
         session['school_id'], session['school_id']),
        fetch_one=True
    )
    if not submission:
        abort(404)
    if marks < 0 or marks > submission['total_marks']:
        flash(f'Marks must be between 0 and {submission["total_marks"]}.', 'danger')
    else:
        query(
            """UPDATE submissions sub
               JOIN assignments a ON a.id = sub.assignment_id
               JOIN students stu ON stu.id = sub.student_id
               JOIN users student_u ON student_u.id = stu.user_id AND student_u.school_id = stu.school_id
               JOIN sections sec ON sec.id = stu.section_id
               JOIN grades g ON g.id = sec.grade_id
               JOIN teachers owner_t ON owner_t.id = a.teacher_id
               JOIN users owner_u ON owner_u.id = owner_t.user_id AND owner_u.school_id = owner_t.school_id
               SET sub.marks_obtained = %s, sub.feedback = %s, sub.graded_by = %s, sub.graded_at = NOW()
               WHERE sub.id = %s AND a.teacher_id = %s
                 AND stu.school_id = %s AND student_u.school_id = %s
                 AND owner_t.school_id = %s AND owner_u.school_id = %s AND g.school_id = %s""",
            (marks, feedback or None, session['user_id'], submission_id, teacher_record['id'],
             session['school_id'], session['school_id'], session['school_id'],
             session['school_id'], session['school_id'])
        )
        flash('Marks and feedback saved.', 'success')
        log_activity(session['user_id'], 'GRADE_SUBMISSION', f'Graded submission {submission_id} with {marks} marks')

    return redirect(url_for(
        'teacher.submissions',
        assignment_id=submission['assignment_id'],
        section_id=submission['section_id']
    ))
