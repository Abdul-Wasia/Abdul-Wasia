from flask import Blueprint, request, redirect, url_for, flash, session, jsonify, abort
from utils.mobile_responses import render_template
from datetime import datetime, date, timedelta
from database.connection import (
    format_time,
    format_time_24,
    query,
    transaction,
    transaction_with_insert_id,
)
from routes.auth_routes import login_required
from routes.leave_workflow import approved_leave_attendance_effects, notify_school_user
from routes.timetable_scheduler import (
    DAYS,
    MAX_PERIODS,
    availability_write_queries,
    generate_timetable,
    load_school_grid,
    load_school_day_period_counts,
    load_school_day_period_counts,
    parse_availability,
)


fa_bp = Blueprint('fa', __name__, url_prefix='/fa')


def _notify_school_user(user_id, message, notification_type, link, school_id):
    query(
        """INSERT INTO notifications (user_id, message, type, link)
           SELECT u.id, %s, %s, %s FROM users u
           WHERE u.id = %s AND u.school_id = %s""",
        (message, notification_type, link, user_id, school_id)
    )


def _log_school_activity(user_id, action, details, school_id):
    query(
        """INSERT INTO activity_log (user_id, school_id, action, details, ip_address)
           SELECT u.id, %s, %s, %s, %s FROM users u
           WHERE u.id = %s AND u.school_id = %s""",
        (school_id, action, details, request.remote_addr or 'unknown', user_id, school_id)
    )


def _schedule_write_queries(form, school_id):
    selected_days = set(form.getlist('school_days'))
    if not selected_days or not selected_days.issubset(DAYS):
        return None, 'Select at least one valid school day.'

    period_count = form.get('period_count', type=int)
    if not period_count or not 1 <= period_count <= MAX_PERIODS:
        return None, f'Choose between 1 and {MAX_PERIODS} teaching periods.'
    day_period_counts = {}
    for day in selected_days:
        day_count = form.get(f'day_{day}_period_count', type=int)
        if day_count is None:
            day_count = period_count
        if not 1 <= day_count <= period_count:
            return None, f'{day} periods must be between 1 and {period_count}.'
        day_period_counts[day] = day_count

    def parse_time(value):
        try:
            return datetime.strptime(value, '%H:%M').time()
        except (TypeError, ValueError):
            return None

    simple_start = form.get('school_start_time', '').strip()
    period_duration = form.get('period_duration_minutes', type=int)
    break_after_period = form.get('break_after_period', type=int)
    break_duration = form.get('break_duration_minutes', type=int)
    break_name = form.get('break_name', 'Break').strip() or 'Break'
    use_simple_setup = any((
        simple_start,
        period_duration is not None,
        break_after_period is not None,
        break_duration is not None,
        bool(form.get('break_name')),
    ))

    periods = []
    if use_simple_setup:
        school_start = parse_time(simple_start)
        if not school_start:
            return None, 'Enter a valid school starting time.'
        if not period_duration or not 5 <= period_duration <= 180:
            return None, 'Period duration must be between 5 and 180 minutes.'

        if break_after_period:
            if not 1 <= break_after_period < period_count:
                return None, f'Break must be placed after Period 1 to Period {period_count - 1}.'
            if not break_duration or not 5 <= break_duration <= 180:
                return None, 'Break duration must be between 5 and 180 minutes.'
        elif break_duration:
            return None, 'Choose the period after which the break will happen.'
        elif break_name and form.get('break_name') not in ('', None):
            break_after_period = None

        current = datetime.combine(date.today(), school_start)
        for period_number in range(1, period_count + 1):
            start_value = current.strftime('%H:%M')
            current += timedelta(minutes=period_duration)
            end_value = current.strftime('%H:%M')
            periods.append({
                'period': period_number,
                'label': f'Period {period_number}',
                'start_time': start_value,
                'end_time': end_value,
                'start_value': datetime.strptime(start_value, '%H:%M').time(),
                'end_value': datetime.strptime(end_value, '%H:%M').time(),
            })
            if break_after_period == period_number:
                current += timedelta(minutes=break_duration)
    else:
        for period_number in range(1, period_count + 1):
            start_value = form.get(f'period_{period_number}_start')
            end_value = form.get(f'period_{period_number}_end')
            label = (form.get(f'period_{period_number}_label') or '').strip() or f'Period {period_number}'
            start_time = parse_time(start_value)
            end_time = parse_time(end_value)
            if not start_time or not end_time or start_time >= end_time:
                return None, f'Enter a valid start and end time for Period {period_number}.'
            if len(label) > 50:
                return None, f'Period {period_number} label must be 50 characters or fewer.'
            if periods and periods[-1]['end_value'] > start_time:
                return None, 'Teaching periods must be in chronological order without overlapping.'
            periods.append({
                'period': period_number,
                'label': label,
                'start_time': start_value,
                'end_time': end_value,
                'start_value': start_time,
                'end_value': end_time,
            })

    breaks = []
    used_break_positions = set()
    if use_simple_setup:
        if break_after_period:
            start_value = periods[break_after_period - 1]['end_time']
            start = datetime.strptime(start_value, '%H:%M')
            end_value = (start + timedelta(minutes=break_duration)).strftime('%H:%M')
            breaks.append({
                'label': break_name,
                'after_period': break_after_period,
                'start_time': start_value,
                'end_time': end_value,
            })
    else:
        for break_number in range(1, 4):
            label = (form.get(f'break_{break_number}_label') or '').strip()
            after_period = form.get(f'break_{break_number}_after_period', type=int)
            start_value = form.get(f'break_{break_number}_start')
            end_value = form.get(f'break_{break_number}_end')
            if not any((label, after_period, start_value, end_value)):
                continue
            start_time = parse_time(start_value)
            end_time = parse_time(end_value)
            if not label or not after_period or not start_time or not end_time or start_time >= end_time:
                return None, f'Complete all fields for Break {break_number}, or leave them blank.'
            if len(label) > 50:
                return None, f'Break {break_number} label must be 50 characters or fewer.'
            if not 1 <= after_period < period_count or after_period in used_break_positions:
                return None, 'Each break must be placed once between two teaching periods.'
            previous_period = periods[after_period - 1]
            next_period = periods[after_period]
            if start_time < previous_period['end_value'] or end_time > next_period['start_value']:
                return None, f'{label} must fit between Period {after_period} and Period {after_period + 1}.'
            used_break_positions.add(after_period)
            breaks.append({
                'label': label,
                'after_period': after_period,
                'start_time': start_value,
                'end_time': end_value,
            })

    statements = [
        ("DELETE FROM school_timetable_breaks WHERE school_id = %s", (school_id,)),
        ("DELETE FROM school_timetable_periods WHERE school_id = %s", (school_id,)),
        ("DELETE FROM school_timetable_days WHERE school_id = %s", (school_id,)),
        ("DELETE FROM school_timetable_day_period_counts WHERE school_id = %s", (school_id,)),
    ]
    statements.extend(
        (
            """INSERT INTO school_timetable_periods
               (school_id, period, label, start_time, end_time)
               VALUES (%s, %s, %s, %s, %s)""",
            (school_id, period['period'], period['label'], period['start_time'], period['end_time']),
        )
        for period in periods
    )
    statements.extend(
        (
            "INSERT INTO school_timetable_days (school_id, day) VALUES (%s, %s)",
            (school_id, day),
        )
        for day in DAYS
        if day in selected_days
    )
    statements.extend(
        (
            """INSERT INTO school_timetable_day_period_counts
               (school_id, day, period_count)
               VALUES (%s, %s, %s)""",
            (school_id, day, day_period_counts[day]),
        )
        for day in DAYS
        if day in selected_days
    )
    statements.extend(
        (
            """INSERT INTO school_timetable_breaks
               (school_id, label, after_period, start_time, end_time)
               VALUES (%s, %s, %s, %s, %s)""",
            (school_id, item['label'], item['after_period'], item['start_time'], item['end_time']),
        )
        for item in breaks
    )
    statements.extend([
        ("DELETE FROM teacher_availability WHERE school_id = %s", (school_id,)),
        ("DELETE FROM teacher_availability_submissions WHERE school_id = %s", (school_id,)),
        ("DELETE FROM timetable_generation_drafts WHERE school_id = %s AND status = 'Draft'", (school_id,)),
    ])
    return statements, None


def _first_period_submission_status(course, current_time):
    student_count = int(course.get('student_count') or 0)
    marked_count = int(course.get('marked_count') or 0)
    if student_count == 0:
        return 'No active students'
    if marked_count >= student_count:
        return 'Submitted'
    if marked_count > 0:
        return 'Partial'
    start_time = format_time(course.get('start_time'))
    if start_time:
        parsed_start = datetime.strptime(format_time_24(course.get('start_time')), '%H:%M').time()
    else:
        parsed_start = None
    if parsed_start and current_time < parsed_start:
        return 'Upcoming'
    return 'Not submitted'


@fa_bp.route('/dashboard')
@login_required(['FA'])
def dashboard():
    school_id = session['school_id']
    fa_record = query(
        """SELECT fa.id FROM fa JOIN users u ON u.id = fa.user_id
           WHERE fa.user_id = %s AND u.school_id = %s""",
        (session['user_id'], school_id), fetch_one=True
    )
    fa_id = fa_record['id'] if fa_record else None
    
    stats = {
        'teachers': query("SELECT COUNT(*) as count FROM teachers WHERE school_id = %s", (school_id,), fetch_one=True)['count'],
        'students': query("SELECT COUNT(*) as count FROM students WHERE school_id = %s AND status = 'Active'", (school_id,), fetch_one=True)['count'],
        'sections': query("SELECT COUNT(*) as count FROM sections sec JOIN grades g ON sec.grade_id = g.id WHERE g.school_id = %s", (school_id,), fetch_one=True)['count'],
    }
    
    today = date.today()
    teacher_attendance = query(
        """SELECT t.name, ta.status 
           FROM teacher_attendance ta
           JOIN teachers t ON ta.teacher_id = t.id
           WHERE t.school_id = %s AND ta.date = %s""",
        (school_id, today),
        fetch=True
    )
    first_period_attendance = query(
        """SELECT t.id AS teacher_id, t.name AS teacher_name,
                  sec.id AS section_id, sec.name AS section_name,
                  g.name AS grade_name, sub.subject_name,
                  MIN(tt.start_time) AS start_time, MAX(tt.end_time) AS end_time,
                  COUNT(DISTINCT CASE WHEN student_u.id IS NOT NULL THEN stu.id END)
                      AS student_count,
                  COUNT(DISTINCT CASE
                      WHEN student_u.id IS NOT NULL AND a.id IS NOT NULL THEN stu.id
                  END) AS marked_count
           FROM timetable tt
           JOIN teachers t ON t.id = tt.teacher_id
           JOIN users teacher_u ON teacher_u.id = t.user_id
               AND teacher_u.school_id = t.school_id
           JOIN sections sec ON sec.id = tt.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects sub ON sub.id = tt.subject_id AND sub.grade_id = g.id
           JOIN subject_teachers st ON st.teacher_id = t.id
               AND st.subject_id = sub.id AND st.section_id = sec.id
           LEFT JOIN students stu ON stu.section_id = sec.id
               AND stu.school_id = t.school_id AND stu.status = 'Active'
           LEFT JOIN users student_u ON student_u.id = stu.user_id
               AND student_u.school_id = t.school_id
           LEFT JOIN attendance a ON a.student_id = stu.id
               AND a.teacher_id = t.id AND a.section_id = sec.id
               AND a.subject_id = sub.id AND a.date = %s
           WHERE tt.day = %s AND tt.period = 1
             AND teacher_u.is_active = 1
             AND t.school_id = %s AND teacher_u.school_id = %s
             AND g.school_id = %s
           GROUP BY t.id, t.name, sec.id, sec.name, g.name, sub.subject_name
           ORDER BY MIN(tt.start_time), g.name, sec.name, t.name""",
        (today, today.strftime('%A'), school_id, school_id, school_id),
        fetch=True
    ) or []
    current_time = datetime.now().time()
    for course in first_period_attendance:
        course['submission_status'] = _first_period_submission_status(course, current_time)

    return render_template(
        'fa/dashboard.html',
        stats=stats,
        teacher_attendance=teacher_attendance,
        first_period_attendance=first_period_attendance,
        today=today
    )

@fa_bp.route('/teacher-attendance', methods=['GET', 'POST'])
@login_required(['FA'])
def teacher_attendance():
    school_id = session['school_id']
    fa_record = query(
        """SELECT fa.id FROM fa JOIN users u ON u.id = fa.user_id
           WHERE fa.user_id = %s AND u.school_id = %s""",
        (session['user_id'], school_id), fetch_one=True
    )
    fa_id = fa_record['id'] if fa_record else None
    
    if request.method == 'POST':
        action = request.form.get('action')
        today = date.today()
        
        if action == 'save_attendance':
            teachers = query("SELECT id FROM teachers WHERE school_id = %s", (school_id,), fetch=True)
            for teacher in teachers:
                tid = teacher['id']
                status = request.form.get(f'status_{tid}')
                notes = request.form.get(f'notes_{tid}', '')
                if status:
                    query(
                        """INSERT INTO teacher_attendance (teacher_id, date, status, marked_by_fa_id, notes)
                           VALUES (%s, %s, %s, %s, %s)
                           ON DUPLICATE KEY UPDATE status = %s, marked_by_fa_id = %s, notes = %s, marked_at = NOW()""",
                        (tid, today, status, fa_id, notes, status, fa_id, notes)
                    )
                    if status == 'Absent':
                        # Notify Principal
                        principal_users = query(
                            """SELECT p.user_id FROM principals p
                               JOIN users u ON u.id = p.user_id
                               WHERE u.school_id = %s""",
                            (school_id,), fetch=True
                        )
                        for p in principal_users:
                            _notify_school_user(
                                p['user_id'], f'Teacher {tid} marked absent today.', 'warning',
                                url_for('principal.dashboard'), school_id
                            )
            flash('Teacher attendance saved.', 'success')
            _log_school_activity(session['user_id'], 'TEACHER_ATTENDANCE', f'Saved attendance for {today}', school_id)
        return redirect(url_for('fa.teacher_attendance'))
    
    # GET: Load all teachers
    teachers = query(
        """SELECT t.*, u.username 
           FROM teachers t
           JOIN users u ON t.user_id = u.id
           WHERE u.is_active = 1 AND t.school_id = %s
           ORDER BY t.name""",
        (school_id,),
        fetch=True
    )
    
    # Auto-sync: if teachers table empty, create from users
    if not teachers:
        users = query(
            """SELECT u.id, u.username FROM users u
               WHERE u.school_id = %s AND u.is_active = 1
                 AND (u.user_type = 'Teacher' OR EXISTS (
                     SELECT 1 FROM user_roles ur
                     WHERE ur.user_id = u.id AND ur.school_id = u.school_id
                       AND ur.user_type = 'Teacher'
                 ))""",
            (school_id,), fetch=True
        )
        for u in users:
            query(
                "INSERT INTO teachers (school_id, user_id, name, subject, phone, email) VALUES (%s, %s, %s, %s, %s, %s)",
                (school_id, u['id'], u['username'], '', u['username'], u['username'])
            )
        teachers = query(
            """SELECT t.*, u.username 
               FROM teachers t
               JOIN users u ON t.user_id = u.id
               WHERE u.is_active = 1 AND t.school_id = %s
               ORDER BY t.name""",
            (school_id,),
            fetch=True
        )
    
    # Check today's attendance
    today = date.today()
    attendance_today = query(
        """SELECT ta.teacher_id, ta.status, ta.notes FROM teacher_attendance ta
           JOIN teachers t ON t.id = ta.teacher_id
           WHERE ta.date = %s AND t.school_id = %s""",
        (today, school_id),
        fetch=True
    )
    attendance_map = {a['teacher_id']: a for a in attendance_today}
    
    return render_template('fa/teacher_attendance.html', teachers=teachers, attendance_map=attendance_map, today=today)

@fa_bp.route('/assign-courses', methods=['GET', 'POST'])
@login_required(['FA'])
def assign_courses():
    school_id = session['school_id']
    fa_record = query(
        """SELECT fa.id FROM fa JOIN users u ON u.id = fa.user_id
           WHERE fa.user_id = %s AND u.school_id = %s""",
        (session['user_id'], school_id), fetch_one=True
    )
    fa_id = fa_record['id'] if fa_record else None
    
    if request.method == 'POST':
        if request.form.get('action') == 'set_load':
            assignment_id = request.form.get('assignment_id', type=int)
            periods_per_week = request.form.get('periods_per_week', type=int)
            assignment = query(
                """SELECT st.id FROM subject_teachers st
                   JOIN teachers t ON t.id = st.teacher_id
                   JOIN sections sec ON sec.id = st.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE st.id = %s AND t.school_id = %s AND g.school_id = %s""",
                (assignment_id, school_id, school_id),
                fetch_one=True
            ) if assignment_id else None
            if not assignment or not periods_per_week or not 1 <= periods_per_week <= 48:
                flash('Choose a valid course assignment and 1–48 periods per week.', 'danger')
            else:
                saved = transaction([(
                    """INSERT INTO timetable_course_loads
                       (assignment_id, periods_per_week, updated_by)
                       VALUES (%s, %s, %s)
                       ON DUPLICATE KEY UPDATE
                         periods_per_week = VALUES(periods_per_week),
                         updated_by = VALUES(updated_by)""",
                    (assignment_id, periods_per_week, session['user_id'])
                )])
                if saved:
                    query(
                        """DELETE FROM timetable_generation_drafts
                           WHERE school_id = %s AND status = 'Draft'""",
                        (school_id,)
                    )
                    flash('Weekly course load updated.', 'success')
                else:
                    flash('Weekly course load could not be saved. Please try again.', 'danger')
            return redirect(url_for('fa.assign_courses'))

        teacher_id = request.form.get('teacher_id')
        subject_id = request.form.get('subject_id')
        section_ids = request.form.getlist('section_ids')
        periods_per_week = request.form.get('periods_per_week', type=int)
        
        if teacher_id and subject_id and section_ids and periods_per_week and 1 <= periods_per_week <= 48:
            valid_teacher = query(
                "SELECT id FROM teachers WHERE id = %s AND school_id = %s",
                (teacher_id, school_id), fetch_one=True
            )
            assigned_count = 0
            failed_load_save = False
            invalid_section = False
            for section_id in section_ids:
                valid_section_subject = query(
                    """SELECT sec.id FROM sections sec
                       JOIN grades g ON g.id = sec.grade_id
                       JOIN subjects sub ON sub.grade_id = g.id AND sub.id = %s
                       WHERE sec.id = %s AND g.school_id = %s""",
                    (subject_id, section_id, school_id), fetch_one=True
                )
                if valid_teacher and valid_section_subject:
                    query(
                        """INSERT INTO subject_teachers (teacher_id, subject_id, section_id, assigned_by)
                       VALUES (%s, %s, %s, %s)
                       ON DUPLICATE KEY UPDATE assigned_by = %s, assigned_at = NOW()""",
                        (teacher_id, subject_id, section_id, session['user_id'], session['user_id'])
                    )
                    assignment = query(
                       """SELECT st.id FROM subject_teachers st
                          JOIN teachers t ON t.id = st.teacher_id
                          JOIN sections sec ON sec.id = st.section_id
                          JOIN grades g ON g.id = sec.grade_id
                          WHERE st.teacher_id = %s AND st.subject_id = %s AND st.section_id = %s
                            AND t.school_id = %s AND g.school_id = %s""",
                       (teacher_id, subject_id, section_id, school_id, school_id),
                       fetch_one=True
                    )
                    if assignment:
                       load_saved = transaction([(
                           """INSERT INTO timetable_course_loads
                              (assignment_id, periods_per_week, updated_by)
                              VALUES (%s, %s, %s)
                              ON DUPLICATE KEY UPDATE
                                periods_per_week = VALUES(periods_per_week),
                                updated_by = VALUES(updated_by)""",
                           (assignment['id'], periods_per_week, session['user_id'])
                       )])
                       assigned_count += 1
                       if not load_saved:
                           failed_load_save = True
                    else:
                        invalid_section = True
                else:
                    invalid_section = True
            
            if assigned_count:
                teacher = query(
                    "SELECT user_id FROM teachers WHERE id = %s AND school_id = %s",
                    (teacher_id, school_id), fetch_one=True
                )
                if teacher:
                    _notify_school_user(
                        teacher['user_id'], 'Your course assignments have been updated.', 'info',
                        url_for('teacher.dashboard'), school_id
                    )
                query(
                    """DELETE FROM timetable_generation_drafts
                       WHERE school_id = %s AND status = 'Draft'""",
                    (school_id,)
                )
                _log_school_activity(session['user_id'], 'ASSIGN_COURSES', f'Assigned subject {subject_id} to teacher {teacher_id}', school_id)
                if failed_load_save or invalid_section:
                    flash('Some course assignments or weekly loads could not be saved; review the list and try again.', 'warning')
                else:
                    flash('Courses and weekly loads assigned successfully.', 'success')
            elif not valid_teacher:
                flash('Choose a valid teacher from this school.', 'danger')
            else:
                flash('Choose a valid subject and at least one section from this school.', 'danger')
        else:
            flash('Choose a teacher, subject, at least one section, and 1-48 weekly periods.', 'danger')
        return redirect(url_for('fa.assign_courses'))
    
    # GET
    teachers = query(
        """SELECT t.*, u.username 
           FROM teachers t
           JOIN users u ON t.user_id = u.id
           WHERE u.is_active = 1 AND t.school_id = %s
           ORDER BY t.name""",
        (school_id,),
        fetch=True
    )
    subjects = query(
        """SELECT s.*, g.name as grade_name FROM subjects s
           JOIN grades g ON s.grade_id = g.id
           WHERE g.school_id = %s ORDER BY g.name, s.subject_name""",
        (school_id,), fetch=True
    )
    sections = query(
        """SELECT s.*, g.name as grade_name 
           FROM sections s 
           JOIN grades g ON s.grade_id = g.id 
           WHERE g.school_id = %s
           ORDER BY g.name, s.name""",
        (school_id,),
        fetch=True
    )
    
    current_assignments = query(
        """SELECT st.*, t.name as teacher_name, s.subject_name, sec.name as section_name, g.name as grade_name
           FROM subject_teachers st
           JOIN teachers t ON st.teacher_id = t.id
           JOIN sections sec ON st.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id
           JOIN subjects s ON st.subject_id = s.id AND s.grade_id = g.id
           LEFT JOIN timetable_course_loads tcl ON tcl.assignment_id = st.id
           WHERE g.school_id = %s AND t.school_id = %s
           ORDER BY t.name, g.name, sec.name, s.subject_name""",
        (school_id, school_id),
        fetch=True
    )
    
    return render_template('fa/assign_courses.html', teachers=teachers, subjects=subjects, sections=sections, current_assignments=current_assignments)

@fa_bp.route('/teacher-availability')
@login_required(['FA'])
def teacher_availability():
    school_id = session['school_id']
    teachers = query(
        """SELECT t.id, t.name, t.subject, tas.status, tas.submitted_at, tas.reviewed_at
           FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           LEFT JOIN teacher_availability_submissions tas
             ON tas.teacher_id = t.id AND tas.school_id = t.school_id
           WHERE t.school_id = %s AND u.is_active = 1
           ORDER BY t.name""",
        (school_id,),
        fetch=True
    ) or []
    assignments = query(
        """SELECT st.teacher_id, s.subject_name, g.name AS grade_name,
                  sec.name AS section_name,
                  COALESCE(tcl.periods_per_week, 0) AS periods_per_week
           FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN subjects s ON s.id = st.subject_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = s.grade_id
           LEFT JOIN timetable_course_loads tcl ON tcl.assignment_id = st.id
           WHERE t.school_id = %s AND g.school_id = %s
           ORDER BY s.subject_name, g.name, sec.name""",
        (school_id, school_id),
        fetch=True
    ) or []
    assignment_map = {}
    for assignment in assignments:
        item = assignment_map.setdefault(assignment['teacher_id'], {
            'subjects': [],
            'grades': [],
            'sections': [],
            'periods_per_week': 0,
        })
        if assignment['subject_name'] not in item['subjects']:
            item['subjects'].append(assignment['subject_name'])
        if assignment['grade_name'] not in item['grades']:
            item['grades'].append(assignment['grade_name'])
        section_label = f"{assignment['grade_name']} - {assignment['section_name']}"
        if section_label not in item['sections']:
            item['sections'].append(section_label)
        item['periods_per_week'] += int(assignment['periods_per_week'] or 0)
    for teacher in teachers:
        summary = assignment_map.get(teacher['id'], {})
        teacher['subjects_list'] = summary.get('subjects', [])
        teacher['grades_list'] = summary.get('grades', [])
        teacher['sections_list'] = summary.get('sections', [])
        teacher['periods_per_week'] = summary.get('periods_per_week', 0)
    return render_template('timetable/teacher_availability.html', teachers=teachers or [])


@fa_bp.route('/teacher-availability/<int:teacher_id>', methods=['GET', 'POST'])
@login_required(['FA'])
def review_teacher_availability(teacher_id):
    school_id = session['school_id']
    teacher = query(
        """SELECT t.id, t.name, t.subject, tas.status, tas.submitted_at, tas.reviewed_at
           FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           LEFT JOIN teacher_availability_submissions tas
             ON tas.teacher_id = t.id AND tas.school_id = t.school_id
           WHERE t.id = %s AND t.school_id = %s AND u.school_id = %s""",
        (teacher_id, school_id, school_id),
        fetch_one=True
    )
    if not teacher:
        abort(404)

    days, periods = load_school_grid(query, school_id)
    if not days or not periods:
        flash('Configure the school timetable before reviewing teacher availability.', 'warning')
        return redirect(url_for('fa.timetable'))

    if request.method == 'POST':
        period_counts = load_school_day_period_counts(
            query,
            school_id,
            days,
            len(periods),
        )
        selected = parse_availability(
            request.form.getlist('available_slots'),
            days,
            periods,
            period_counts,
        )
        if selected is None:
            flash('Availability contains a slot outside the current school timetable.', 'danger')
            return redirect(url_for('fa.review_teacher_availability', teacher_id=teacher_id))
        if not transaction(availability_write_queries(
            school_id, teacher_id, selected, 'Reviewed', session['user_id']
        )):
            flash('Teacher availability could not be saved. Please try again.', 'danger')
            return redirect(url_for('fa.review_teacher_availability', teacher_id=teacher_id))
        flash('Teacher availability reviewed and saved.', 'success')
        return redirect(url_for('fa.teacher_availability'))

    availability_rows = query(
        """SELECT day, period FROM teacher_availability
           WHERE teacher_id = %s AND school_id = %s""",
        (teacher_id, school_id),
        fetch=True
    ) or []
    selected_slots = {(row['day'], int(row['period'])) for row in availability_rows}
    period_counts = load_school_day_period_counts(
        query,
        school_id,
        days,
        len(periods),
    )
    return render_template(
        'timetable/availability_form.html',
        mode='review',
        teacher=teacher,
        days=days,
        periods=periods,
        selected_slots=selected_slots,
        period_counts=period_counts,
    )


@fa_bp.route('/teachers/<int:teacher_id>/profile', methods=['GET', 'POST'])
@login_required(['FA'])
def teacher_profile(teacher_id):
    school_id = session['school_id']
    teacher = query(
        """SELECT t.*, u.username, u.email, u.phone, u.is_active
           FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE t.id = %s AND t.school_id = %s AND u.school_id = %s""",
        (teacher_id, school_id, school_id),
        fetch_one=True
    )
    if not teacher:
        abort(404)

    if request.method == 'POST':
        action = request.form.get('action')
        if action == 'set_load':
            assignment_id = request.form.get('assignment_id', type=int)
            periods_per_week = request.form.get('periods_per_week', type=int)
            assignment = query(
                """SELECT st.id FROM subject_teachers st
                   JOIN teachers t ON t.id = st.teacher_id
                   JOIN sections sec ON sec.id = st.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE st.id = %s AND st.teacher_id = %s
                     AND t.school_id = %s AND g.school_id = %s""",
                (assignment_id, teacher_id, school_id, school_id),
                fetch_one=True
            ) if assignment_id else None
            if not assignment or periods_per_week is None or not 1 <= periods_per_week <= 48:
                flash('Choose a valid assignment and 1–48 periods per week.', 'danger')
            elif transaction([(
                """INSERT INTO timetable_course_loads
                   (assignment_id, periods_per_week, updated_by)
                   VALUES (%s, %s, %s)
                   ON DUPLICATE KEY UPDATE
                     periods_per_week = VALUES(periods_per_week),
                     updated_by = VALUES(updated_by)""",
                (assignment_id, periods_per_week, session['user_id']),
            )]):
                query(
                    "DELETE FROM timetable_generation_drafts WHERE school_id = %s AND status = 'Draft'",
                    (school_id,),
                )
                flash('Period load updated.', 'success')
            else:
                flash('Period load could not be updated.', 'danger')

        elif action == 'add_assignment':
            subject_id = request.form.get('subject_id', type=int)
            section_ids = request.form.getlist('section_ids')
            periods_per_week = request.form.get('periods_per_week', type=int)
            if not subject_id or not section_ids or periods_per_week is None or not 1 <= periods_per_week <= 48:
                flash('Choose a subject, at least one section, and 1–48 periods.', 'danger')
            else:
                added = 0
                invalid = False
                for section_id in section_ids:
                    valid = query(
                        """SELECT sec.id FROM sections sec
                           JOIN grades g ON g.id = sec.grade_id
                           JOIN subjects s ON s.grade_id = g.id
                           WHERE sec.id = %s AND s.id = %s
                             AND g.school_id = %s""",
                        (section_id, subject_id, school_id),
                        fetch_one=True
                    )
                    if not valid:
                        invalid = True
                        continue
                    assignment_id = query(
                        """INSERT INTO subject_teachers
                           (teacher_id, subject_id, section_id, assigned_by)
                           VALUES (%s, %s, %s, %s)
                           ON DUPLICATE KEY UPDATE assigned_by = %s, assigned_at = NOW()""",
                        (teacher_id, subject_id, section_id, session['user_id'], session['user_id'])
                    )
                    assignment = query(
                        """SELECT st.id FROM subject_teachers st
                           JOIN teachers t ON t.id = st.teacher_id
                           JOIN sections sec ON sec.id = st.section_id
                           JOIN grades g ON g.id = sec.grade_id
                           WHERE st.teacher_id = %s AND st.subject_id = %s
                             AND st.section_id = %s AND t.school_id = %s
                             AND g.school_id = %s""",
                        (teacher_id, subject_id, section_id, school_id, school_id),
                        fetch_one=True
                    )
                    if assignment:
                        saved = transaction([(
                            """INSERT INTO timetable_course_loads
                               (assignment_id, periods_per_week, updated_by)
                               VALUES (%s, %s, %s)
                               ON DUPLICATE KEY UPDATE
                                 periods_per_week = VALUES(periods_per_week),
                                 updated_by = VALUES(updated_by)""",
                            (assignment['id'], periods_per_week, session['user_id']),
                        )])
                        if saved:
                            added += 1
                        else:
                            invalid = True
                    else:
                        invalid = True
                if added:
                    query(
                        "DELETE FROM timetable_generation_drafts WHERE school_id = %s AND status = 'Draft'",
                        (school_id,),
                    )
                    _notify_school_user(
                        teacher['user_id'],
                        'Your course assignments have been updated.',
                        'info',
                        url_for('teacher.dashboard'),
                        school_id,
                    )
                    flash(
                        'Assignments updated.' if not invalid else 'Assignments partly updated; review invalid sections.',
                        'success' if not invalid else 'warning',
                    )
                else:
                    flash('No valid assignments could be added.', 'danger')

        elif action == 'remove_assignment':
            assignment_id = request.form.get('assignment_id', type=int)
            deleted = transaction([(
                """DELETE st FROM subject_teachers st
                   JOIN teachers t ON t.id = st.teacher_id
                   JOIN sections sec ON sec.id = st.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE st.id = %s AND st.teacher_id = %s
                     AND t.school_id = %s AND g.school_id = %s""",
                (assignment_id, teacher_id, school_id, school_id),
            )])
            if deleted:
                flash('Assignment removed.', 'success')
            else:
                flash('Assignment could not be removed.', 'danger')
        else:
            abort(400)
        return redirect(url_for('fa.teacher_profile', teacher_id=teacher_id))

    assignments = query(
        """SELECT st.id, st.assigned_at, s.subject_name, s.type AS subject_type,
                  g.name AS grade_name, sec.name AS section_name,
                  COALESCE(tcl.periods_per_week, 0) AS periods_per_week
           FROM subject_teachers st
           JOIN subjects s ON s.id = st.subject_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.id = s.grade_id
           LEFT JOIN timetable_course_loads tcl ON tcl.assignment_id = st.id
           JOIN teachers t ON t.id = st.teacher_id
           WHERE st.teacher_id = %s AND t.school_id = %s AND g.school_id = %s
           ORDER BY g.name, sec.name, s.subject_name""",
        (teacher_id, school_id, school_id),
        fetch=True
    ) or []
    subjects = query(
        """SELECT s.id, s.subject_name, g.name AS grade_name
           FROM subjects s JOIN grades g ON g.id = s.grade_id
           WHERE g.school_id = %s
           ORDER BY g.name, s.subject_name""",
        (school_id,),
        fetch=True
    ) or []
    sections = query(
        """SELECT sec.id, sec.name AS section_name, g.name AS grade_name
           FROM sections sec JOIN grades g ON g.id = sec.grade_id
           WHERE g.school_id = %s
           ORDER BY g.name, sec.name""",
        (school_id,),
        fetch=True
    ) or []
    availability_rows = query(
        """SELECT day, period FROM teacher_availability
           WHERE teacher_id = %s AND school_id = %s
           ORDER BY FIELD(day, 'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'), period""",
        (teacher_id, school_id),
        fetch=True
    ) or []
    submission = query(
        """SELECT status, submitted_at, reviewed_at
           FROM teacher_availability_submissions
           WHERE teacher_id = %s AND school_id = %s""",
        (teacher_id, school_id),
        fetch_one=True
    )

    return render_template(
        'fa/teacher_profile.html',
        teacher=teacher,
        assignments=assignments,
        subjects=subjects,
        sections=sections,
        availability_rows=availability_rows,
        submission=submission,
    )

@fa_bp.route('/assign-courses/remove/<int:assignment_id>', methods=['POST'])
@login_required(['FA'])
def remove_assignment(assignment_id):
    school_id = session['school_id']
    query(
        """DELETE st FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE st.id = %s AND t.school_id = %s AND g.school_id = %s""",
        (assignment_id, school_id, school_id)
    )
    query(
        """DELETE FROM timetable_generation_drafts
           WHERE school_id = %s AND status = 'Draft'""",
        (school_id,)
    )
    flash('Assignment removed.', 'success')
    _log_school_activity(session['user_id'], 'REMOVE_ASSIGNMENT', f'Removed assignment {assignment_id}', school_id)
    return redirect(url_for('fa.assign_courses'))


def _create_timetable_draft(school_id, user_id):
    days, periods = load_school_grid(query, school_id)
    if not days or not periods:
        return None, 'Configure school days and teaching periods before generating a timetable.'

    assignments = query(
        """SELECT st.id AS assignment_id, st.teacher_id, st.subject_id, st.section_id,
                  sub.type AS subject_type, tcl.periods_per_week, t.name AS teacher_name,
                  u.is_active,
                  sub.subject_name, g.name AS grade_name, sec.name AS section_name
           FROM subject_teachers st
           JOIN teachers t ON t.id = st.teacher_id
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN subjects sub ON sub.id = st.subject_id AND sub.grade_id = g.id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           LEFT JOIN timetable_course_loads tcl ON tcl.assignment_id = st.id
           WHERE t.school_id = %s AND g.school_id = %s
           ORDER BY g.name, sec.name, sub.subject_name, t.name""",
        (school_id, school_id),
        fetch=True
    ) or []
    if not assignments:
        return None, 'Assign teachers to subjects and sections before generating a timetable.'

    inactive_teachers = sorted({
        item['teacher_name'] for item in assignments
        if not int(item.get('is_active') or 0)
    })
    if inactive_teachers:
        return None, 'Reassign or reactivate these teachers before generating: ' + ', '.join(inactive_teachers) + '.'

    missing_loads = [
        item for item in assignments
        if not item.get('periods_per_week')
        or not 1 <= int(item['periods_per_week']) <= MAX_PERIODS * len(DAYS)
    ]
    if missing_loads:
        return None, 'Set a valid weekly load (1-48) for every course assignment in Assign Courses first.'

    teacher_ids = {int(item['teacher_id']) for item in assignments}
    reviewed_rows = query(
        """SELECT teacher_id FROM teacher_availability_submissions
           WHERE school_id = %s AND status = 'Reviewed'""",
        (school_id,),
        fetch=True
    ) or []
    reviewed_teacher_ids = {int(row['teacher_id']) for row in reviewed_rows}
    unreviewed = sorted(teacher_ids - reviewed_teacher_ids)
    if unreviewed:
        teacher_names = {int(item['teacher_id']): item['teacher_name'] for item in assignments}
        names = ', '.join(teacher_names.get(teacher_id, str(teacher_id)) for teacher_id in unreviewed)
        return None, f'FA must review availability for every assigned teacher before generating: {names}.'

    availability_rows = query(
        """SELECT teacher_id, day, period FROM teacher_availability
           WHERE school_id = %s""",
        (school_id,),
        fetch=True
    ) or []
    availability = {
        (int(row['teacher_id']), row['day'], int(row['period']))
        for row in availability_rows
    }
    period_counts = load_school_day_period_counts(
        query,
        school_id,
        days,
        len(periods),
    )
    slots, unplaced = generate_timetable(
        assignments,
        days,
        periods,
        availability,
        period_counts=period_counts,
    )
    statements = [(
        """INSERT INTO timetable_generation_drafts
           (school_id, created_by, unplaced_count)
           VALUES (%s, %s, %s)""",
        (school_id, user_id, len(unplaced)),
    )]
    statements.extend(
        (
            """INSERT INTO timetable_draft_slots
               (draft_id, assignment_id, occurrence, section_id, subject_id, teacher_id, day, period,
                start_time, end_time, room_type)
               VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)""",
            lambda draft_id, slot=slot: (
                draft_id,
                slot['assignment_id'],
                slot['occurrence'],
                slot['section_id'],
                slot['subject_id'],
                slot['teacher_id'],
                slot['day'],
                slot['period'],
                slot['start_time'],
                slot['end_time'],
                slot['room_type'],
            ),
        )
        for slot in slots
    )
    statements.extend(
        (
            """INSERT INTO timetable_draft_unplaced
               (draft_id, assignment_id, occurrence, reason)
               VALUES (%s, %s, %s, %s)""",
            lambda draft_id, item=item: (
                draft_id,
                item['assignment_id'],
                item['occurrence'],
                item['reason'],
            ),
        )
        for item in unplaced
    )
    draft_id = transaction_with_insert_id(statements)
    if not draft_id:
        return None, 'The timetable draft could not be saved. Please try again.'
    query(
        """DELETE FROM timetable_generation_drafts
           WHERE school_id = %s AND status = 'Draft' AND id <> %s""",
        (school_id, draft_id)
    )
    return draft_id, None


def _publish_timetable_draft(school_id, draft_id):
    draft = query(
        """SELECT id, unplaced_count FROM timetable_generation_drafts
           WHERE id = %s AND school_id = %s AND status = 'Draft'""",
        (draft_id, school_id),
        fetch_one=True
    )
    if not draft:
        return False, 'That timetable draft is no longer available.'
    slot_count = query(
        "SELECT COUNT(*) AS total FROM timetable_draft_slots WHERE draft_id = %s",
        (draft_id,),
        fetch_one=True
    )
    if not slot_count or not int(slot_count.get('total') or 0):
        return False, 'This draft has no scheduled lessons to publish.'

    published = transaction([
        (
            """DELETE tt FROM timetable tt
               JOIN sections sec ON sec.id = tt.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE g.school_id = %s""",
            (school_id,),
        ),
        (
            """INSERT INTO timetable
               (section_id, subject_id, teacher_id, day, period, start_time, end_time, room_type)
               SELECT section_id, subject_id, teacher_id, day, period,
                      start_time, end_time, room_type
               FROM timetable_draft_slots
               WHERE draft_id = %s""",
            (draft_id,),
        ),
        (
            """UPDATE timetable_generation_drafts
               SET status = 'Published', published_at = NOW()
               WHERE id = %s AND school_id = %s AND status = 'Draft'""",
            (draft_id, school_id),
        ),
    ])
    if not published:
        return False, 'The timetable could not be published. The current schedule was kept.'
    return True, f"Timetable published with {int(draft['unplaced_count'] or 0)} lesson(s) left unplaced."


@fa_bp.route('/timetable', methods=['GET', 'POST'])
@login_required(['FA'])
def timetable():
    school_id = session['school_id']
    if request.method == 'POST':
        action = request.form.get('action')

        if action == 'save_schedule':
            statements, error = _schedule_write_queries(request.form, school_id)
            if error:
                period_count = request.form.get('period_count', type=int) or 0
                draft_grid = {
                    'period_count': period_count,
                    'school_days': request.form.getlist('school_days'),
                    'day_period_counts': {
                        day: request.form.get(f'day_{day}_period_count', type=int)
                        or period_count
                        for day in request.form.getlist('school_days')
                    },
                    'school_start_time': request.form.get('school_start_time', '').strip(),
                    'period_duration_minutes': request.form.get('period_duration_minutes', '').strip(),
                    'break_name': request.form.get('break_name', '').strip(),
                    'break_after_period': request.form.get('break_after_period', '').strip(),
                    'break_duration_minutes': request.form.get('break_duration_minutes', '').strip(),
                    'periods': [],
                    'breaks': [],
                }
                for period_number in range(1, min(period_count or 0, MAX_PERIODS) + 1):
                    draft_grid['periods'].append({
                        'period': period_number,
                        'label': request.form.get(f'period_{period_number}_label', '').strip()
                        or f'Period {period_number}',
                        'start_time': request.form.get(f'period_{period_number}_start', '').strip(),
                        'end_time': request.form.get(f'period_{period_number}_end', '').strip(),
                    })
                for break_number in range(1, 4):
                    label = request.form.get(f'break_{break_number}_label', '').strip()
                    after_period = request.form.get(f'break_{break_number}_after_period', type=int)
                    start_time = request.form.get(f'break_{break_number}_start', '').strip()
                    end_time = request.form.get(f'break_{break_number}_end', '').strip()
                    if any((label, after_period, start_time, end_time)):
                        draft_grid['breaks'].append({
                            'label': label,
                            'after_period': after_period,
                            'start_time': start_time,
                            'end_time': end_time,
                        })
                session['timetable_schedule_draft'] = draft_grid
                flash(error, 'danger')
            elif transaction(statements):
                session.pop('timetable_schedule_draft', None)
                flash('School periods and breaks saved. Teachers must submit availability for the updated schedule.', 'success')
                _log_school_activity(session['user_id'], 'TIMETABLE_SETUP', 'Updated school periods and breaks', school_id)
            else:
                flash('School timetable settings could not be saved. Please try again.', 'danger')
            return redirect(url_for('fa.timetable', section_id=request.form.get('section_id', type=int)))

        if action == 'generate':
            draft_id, error = _create_timetable_draft(school_id, session['user_id'])
            if error:
                flash(error, 'warning')
            else:
                draft = query(
                    """SELECT unplaced_count FROM timetable_generation_drafts
                       WHERE id = %s AND school_id = %s""",
                    (draft_id, school_id),
                    fetch_one=True
                )
                if draft and int(draft.get('unplaced_count') or 0):
                    flash(
                        f"Draft generated. {int(draft['unplaced_count'])} lesson(s) need attention; review the unplaced list before publishing.",
                        'warning'
                    )
                else:
                    flash('Conflict-free timetable draft generated. Review it before publishing.', 'success')
            return redirect(url_for(
                'fa.timetable',
                section_id=request.form.get('section_id', type=int),
                draft_id=draft_id
            ))

        if action == 'publish':
            draft_id = request.form.get('draft_id', type=int)
            if not draft_id:
                flash('Choose a valid timetable draft to publish.', 'danger')
            else:
                published, message = _publish_timetable_draft(school_id, draft_id)
                flash(message, 'success' if published else 'danger')
                if published:
                    _log_school_activity(
                        session['user_id'], 'TIMETABLE_PUBLISH',
                        f'Published generated timetable draft {draft_id}', school_id
                    )
            return redirect(url_for('fa.timetable', section_id=request.form.get('section_id', type=int)))

        if action == 'add':
            section_id = request.form.get('section_id', type=int)
            subject_id = request.form.get('subject_id', type=int)
            teacher_id = request.form.get('teacher_id', type=int)
            day = request.form.get('day')
            period = request.form.get('period', type=int)
            start_time = request.form.get('start_time')
            end_time = request.form.get('end_time')
            room_type = request.form.get('room_type', 'Classroom')
            valid_days = set(DAYS)
            configured_days, configured_periods = load_school_grid(query, school_id)
            has_school_schedule = bool(configured_days and configured_periods)

            if not all([section_id, subject_id, teacher_id, day, period]) \
                    or (not has_school_schedule and not all([start_time, end_time])) \
                    or day not in valid_days or not 1 <= period <= MAX_PERIODS:
                flash('Choose a section, subject, teacher, day, period and times.', 'danger')
                return redirect(url_for('fa.timetable', section_id=section_id))

            if has_school_schedule:
                period_config = next(
                    (item for item in configured_periods if int(item['period']) == period),
                    None
                )
                if day not in configured_days or not period_config:
                    flash('Choose an active day and a configured teaching period.', 'danger')
                    return redirect(url_for('fa.timetable', section_id=section_id))
                day_period_counts = load_school_day_period_counts(
                    query,
                    school_id,
                    configured_days,
                    len(configured_periods),
                )
                if period > day_period_counts.get(day, len(configured_periods)):
                    flash(f'{day} has only {day_period_counts.get(day)} periods configured.', 'danger')
                    return redirect(url_for('fa.timetable', section_id=section_id))
                start_time = format_time_24(period_config['start_time'])
                end_time = format_time_24(period_config['end_time'])
                availability_review = query(
                    """SELECT status FROM teacher_availability_submissions
                       WHERE teacher_id = %s AND school_id = %s""",
                    (teacher_id, school_id),
                    fetch_one=True
                )
                available_slot = query(
                    """SELECT teacher_id FROM teacher_availability
                       WHERE teacher_id = %s AND school_id = %s AND day = %s AND period = %s""",
                    (teacher_id, school_id, day, period),
                    fetch_one=True
                )
                if not availability_review or availability_review.get('status') != 'Reviewed':
                    flash("FA must review this teacher's availability before scheduling a manual slot.", 'danger')
                    return redirect(url_for('fa.timetable', section_id=section_id))
                if not available_slot:
                    flash('This teacher is not marked available for the selected period.', 'danger')
                    return redirect(url_for('fa.timetable', section_id=section_id))

            matching_subject = query(
                """SELECT sub.id FROM subjects sub
                   JOIN sections sec ON sec.grade_id = sub.grade_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE sub.id = %s AND sec.id = %s AND g.school_id = %s""",
                (subject_id, section_id, school_id),
                fetch_one=True
            )
            if not matching_subject:
                flash('That subject does not belong to the selected section grade.', 'danger')
                return redirect(url_for('fa.timetable', section_id=section_id))

            assigned = query(
                """SELECT st.id FROM subject_teachers st
                   JOIN teachers t ON t.id = st.teacher_id
                   JOIN sections sec ON sec.id = st.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   JOIN subjects sub ON sub.id = st.subject_id AND sub.grade_id = g.id
                   WHERE st.teacher_id = %s AND st.subject_id = %s
                     AND st.section_id = %s AND t.school_id = %s AND g.school_id = %s""",
                (teacher_id, subject_id, section_id, school_id, school_id),
                fetch_one=True
            )
            if not assigned:
                flash('Assign this teacher to the subject and section before scheduling it.', 'danger')
                return redirect(url_for('fa.timetable', section_id=section_id))

            teacher_clash = query(
                """SELECT tt.id, CONCAT(g.name, ' - ', sec.name) as section_label
                   FROM timetable tt
                   JOIN sections sec ON tt.section_id = sec.id
                   JOIN grades g ON sec.grade_id = g.id
                   JOIN teachers t ON t.id = tt.teacher_id
                   WHERE tt.teacher_id = %s AND tt.day = %s AND tt.period = %s
                     AND g.school_id = %s AND t.school_id = %s""",
                (teacher_id, day, period, school_id, school_id),
                fetch_one=True
            )
            if teacher_clash:
                flash(
                    f'This teacher already teaches {teacher_clash["section_label"]} in that period.',
                    'danger'
                )
                return redirect(url_for('fa.timetable', section_id=section_id))

            section_clash = query(
                """SELECT tt.id FROM timetable tt
                   JOIN sections sec ON sec.id = tt.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE tt.section_id = %s AND tt.day = %s AND tt.period = %s
                     AND g.school_id = %s""",
                (section_id, day, period, school_id),
                fetch_one=True
            )
            if section_clash:
                flash('That section already has a subject in this period.', 'danger')
                return redirect(url_for('fa.timetable', section_id=section_id))

            slot_id = query(
                """INSERT INTO timetable (section_id, subject_id, teacher_id, day, period, start_time, end_time, room_type)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s)""",
                (section_id, subject_id, teacher_id, day, period, start_time, end_time, room_type)
            )
            if slot_id:
                query(
                    """DELETE FROM timetable_generation_drafts
                       WHERE school_id = %s AND status = 'Draft'""",
                    (school_id,)
                )
                flash('Timetable slot added.', 'success')
                _log_school_activity(session['user_id'], 'TIMETABLE_ADD', f'Added timetable for section {section_id}', school_id)
            else:
                flash('The timetable slot could not be added. Please try again.', 'danger')
            
        elif action == 'delete':
            slot_id = request.form.get('slot_id')
            query(
                """DELETE tt FROM timetable tt
                   JOIN sections sec ON sec.id = tt.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE tt.id = %s AND g.school_id = %s""",
                (slot_id, school_id)
            )
            query(
                """DELETE FROM timetable_generation_drafts
                   WHERE school_id = %s AND status = 'Draft'""",
                (school_id,)
            )
            flash('Timetable slot deleted.', 'success')
            _log_school_activity(session['user_id'], 'TIMETABLE_DELETE', f'Deleted timetable slot {slot_id}', school_id)
        
        return redirect(url_for('fa.timetable', section_id=request.form.get('section_id', type=int)))
    
    # GET
    sections = query(
        """SELECT s.*, g.name as grade_name 
           FROM sections s 
           JOIN grades g ON s.grade_id = g.id 
           WHERE g.school_id = %s
           ORDER BY g.id, s.name""",
        (school_id,),
        fetch=True
    )
    selected_section_id = request.args.get('section_id', type=int)
    if not selected_section_id and sections:
        selected_section_id = sections[0]['id']

    configured_days, configured_periods = load_school_grid(query, school_id)
    school_schedule_configured = bool(configured_days and configured_periods)
    schedule_draft = session.pop('timetable_schedule_draft', None)
    if schedule_draft:
        period_count = int(schedule_draft.get('period_count') or len(configured_periods) or MAX_PERIODS)
        configured_days = schedule_draft.get('school_days') or configured_days
        day_period_counts = schedule_draft.get('day_period_counts') or {}
        periods = schedule_draft.get('periods') or []
        breaks = schedule_draft.get('breaks') or []
        school_schedule_configured = bool(configured_days and periods)
        simple_schedule_defaults = {
            'school_start_time': schedule_draft.get('school_start_time', ''),
            'period_duration_minutes': schedule_draft.get('period_duration_minutes', ''),
            'break_name': schedule_draft.get('break_name', ''),
            'break_after_period': schedule_draft.get('break_after_period', ''),
            'break_duration_minutes': schedule_draft.get('break_duration_minutes', ''),
        }
    else:
        period_count = len(configured_periods) if configured_periods else MAX_PERIODS
        periods = configured_periods
        breaks = query(
            """SELECT label, after_period, start_time, end_time
               FROM school_timetable_breaks WHERE school_id = %s
               ORDER BY after_period""",
            (school_id,),
            fetch=True
        ) or []
        day_period_counts = load_school_day_period_counts(
            query,
            school_id,
            configured_days or list(DAYS),
            period_count,
        )
        school_start_time = format_time_24(periods[0].get('start_time')) if periods else ''
        period_duration_minutes = ''
        if len(periods) >= 2:
            first_start = datetime.strptime(format_time_24(periods[0].get('start_time')), '%H:%M')
            first_end = datetime.strptime(format_time_24(periods[0].get('end_time')), '%H:%M')
            period_duration_minutes = str(int((first_end - first_start).total_seconds() // 60))
        elif periods and periods[0].get('start_time') and periods[0].get('end_time'):
            first_start = datetime.strptime(format_time_24(periods[0].get('start_time')), '%H:%M')
            first_end = datetime.strptime(format_time_24(periods[0].get('end_time')), '%H:%M')
            period_duration_minutes = str(int((first_end - first_start).total_seconds() // 60))
        break_after_period = ''
        break_name = ''
        break_duration_minutes = ''
        if breaks:
            break_after_period = str(breaks[0].get('after_period') or '')
            break_name = breaks[0].get('label') or ''
            break_start = datetime.strptime(format_time_24(breaks[0].get('start_time')), '%H:%M')
            break_end = datetime.strptime(format_time_24(breaks[0].get('end_time')), '%H:%M')
            break_duration_minutes = str(int((break_end - break_start).total_seconds() // 60))
        simple_schedule_defaults = {
            'school_start_time': school_start_time,
            'period_duration_minutes': period_duration_minutes,
            'break_name': break_name,
            'break_after_period': break_after_period,
            'break_duration_minutes': break_duration_minutes,
        }
    days = configured_days or list(DAYS)
    if not periods:
        periods = [
            {
                'period': period_number,
                'label': f'Period {period_number}',
                'start_time': None,
                'end_time': None,
            }
            for period_number in range(1, MAX_PERIODS + 1)
        ]
    timetable_data = query(
        """SELECT tt.*, s.name as section_name, g.name as grade_name, sub.subject_name, t.name as teacher_name
           FROM timetable tt
           JOIN sections s ON tt.section_id = s.id
           JOIN grades g ON s.grade_id = g.id
           JOIN subjects sub ON tt.subject_id = sub.id
           JOIN teachers t ON tt.teacher_id = t.id
           WHERE tt.section_id = %s AND g.school_id = %s AND t.school_id = %s
           ORDER BY FIELD(tt.day, 'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'),
                    tt.period""",
        (selected_section_id, school_id, school_id),
        fetch=True
    ) or []
    current_day_set = set(days)
    current_periods = list(periods)
    current_period_numbers = {int(period['period']) for period in current_periods}
    for slot in timetable_data:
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
    
    subjects = query(
        """SELECT s.*, g.name as grade_name FROM subjects s
           JOIN grades g ON s.grade_id = g.id
           WHERE g.school_id = %s
           ORDER BY g.id, s.subject_name""",
        (school_id,),
        fetch=True
    )
    teachers = query(
        """SELECT t.*, u.username FROM teachers t JOIN users u ON t.user_id = u.id
           WHERE u.is_active = 1 AND t.school_id = %s AND u.school_id = %s ORDER BY t.name""",
        (school_id, school_id), fetch=True
    )
    
    draft = query(
        """SELECT d.id, d.unplaced_count, d.created_at,
                  (SELECT COUNT(*) FROM timetable_draft_slots ds WHERE ds.draft_id = d.id) AS placed_count
           FROM timetable_generation_drafts d
           WHERE d.school_id = %s AND d.status = 'Draft'
           ORDER BY d.id DESC LIMIT 1""",
        (school_id,),
        fetch_one=True
    )
    draft_slots = []
    unplaced_lessons = []
    if draft:
        draft_slots = query(
            """SELECT ds.*, sub.subject_name, t.name AS teacher_name
               FROM timetable_draft_slots ds
               JOIN subjects sub ON sub.id = ds.subject_id
               JOIN teachers t ON t.id = ds.teacher_id
               JOIN sections sec ON sec.id = ds.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE ds.draft_id = %s AND ds.section_id = %s
                 AND g.school_id = %s AND t.school_id = %s
               ORDER BY ds.period""",
            (draft['id'], selected_section_id, school_id, school_id),
            fetch=True
        ) or []
        unplaced_lessons = query(
            """SELECT du.occurrence, du.reason, sub.subject_name, t.name AS teacher_name,
                      g.name AS grade_name, sec.name AS section_name
               FROM timetable_draft_unplaced du
               JOIN subject_teachers st ON st.id = du.assignment_id
               JOIN teachers t ON t.id = st.teacher_id
               JOIN subjects sub ON sub.id = st.subject_id
               JOIN sections sec ON sec.id = st.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE du.draft_id = %s AND t.school_id = %s AND g.school_id = %s
               ORDER BY g.name, sec.name, sub.subject_name, du.occurrence""",
            (draft['id'], school_id, school_id),
            fetch=True
        ) or []
    
    return render_template(
        'fa/timetable.html',
        timetable=timetable_data,
        sections=sections,
        subjects=subjects,
        teachers=teachers,
        days=days,
        configured_days=configured_days,
        school_schedule_configured=school_schedule_configured,
        period_count=period_count,
        periods=periods,
        current_days=current_days,
        current_periods=current_periods,
        breaks=breaks,
        day_period_counts=day_period_counts,
        simple_schedule_defaults=simple_schedule_defaults,
        selected_section_id=selected_section_id,
        draft=draft,
        draft_slots=draft_slots,
        unplaced_lessons=unplaced_lessons,
    )

@fa_bp.route('/students')
@login_required(['FA'])
def students():
    school_id = session['school_id']
    grade_id = request.args.get('grade_id', type=int)
    section_id = request.args.get('section_id', type=int)
    search = request.args.get('search', '').strip()
    
    grades = query("SELECT * FROM grades WHERE school_id = %s ORDER BY name", (school_id,), fetch=True)
    
    sections = []
    if grade_id:
        sections = query(
            """SELECT sec.* FROM sections sec JOIN grades g ON g.id = sec.grade_id
               WHERE sec.grade_id = %s AND g.school_id = %s ORDER BY sec.name""",
            (grade_id, school_id), fetch=True
        )
    
    students_query = """
        SELECT s.*, sec.name as section_name, g.name as grade_name
        FROM students s
        LEFT JOIN sections sec ON s.section_id = sec.id
        LEFT JOIN grades g ON sec.grade_id = g.id
        WHERE s.status = 'Active' AND s.school_id = %s
    """
    params = [school_id]
    
    if grade_id:
        students_query += " AND g.id = %s"
        params.append(grade_id)
    if section_id:
        students_query += " AND s.section_id = %s"
        params.append(section_id)
    if search:
        students_query += " AND (s.name LIKE %s OR s.student_system_id LIKE %s OR s.roll_number LIKE %s)"
        params.extend([f'%{search}%', f'%{search}%', f'%{search}%'])
    
    students_query += " ORDER BY g.name, sec.name, s.roll_number"
    
    students_list = query(students_query, tuple(params), fetch=True)
    
    return render_template('fa/students.html', students=students_list, grades=grades, sections=sections, 
                         selected_grade=grade_id, selected_section=section_id, search=search)

@fa_bp.route('/reports')
@login_required(['FA'])
def reports():
    school_id = session['school_id']
    # Section-wise summary
    report = query(
        """SELECT g.name as grade_name, sec.name as section_name, sec.capacity,
              COUNT(s.id) as student_count,
              COUNT(CASE WHEN s.status = 'Active' THEN 1 END) as active_count
           FROM sections sec
           JOIN grades g ON sec.grade_id = g.id
           LEFT JOIN students s ON sec.id = s.section_id
           WHERE g.school_id = %s
           GROUP BY sec.id, g.name
           ORDER BY g.name, sec.name""",
        (school_id,),
        fetch=True
    )

    return render_template('fa/reports.html', report=report)


@fa_bp.route('/exam-schedule', methods=['GET', 'POST'])
@login_required(['FA'])
def exam_schedule():
    school_id = session['school_id']
    if request.method == 'POST':
        subject_id = request.form.get('subject_id', type=int)
        grade_id = request.form.get('grade_id', type=int)
        exam_type = request.form.get('exam_type')
        exam_date = request.form.get('exam_date')
        start_time = request.form.get('start_time')
        end_time = request.form.get('end_time')
        room = request.form.get('room', '').strip()
        if subject_id and grade_id and exam_type and exam_date:
            grade_subject = query(
                """SELECT g.id FROM grades g JOIN subjects s ON s.grade_id = g.id
                   WHERE g.id = %s AND s.id = %s AND g.school_id = %s""",
                (grade_id, subject_id, school_id), fetch_one=True
            )
            if not grade_subject:
                flash('Choose a subject and grade from this school.', 'danger')
                return redirect(url_for('fa.exam_schedule'))
            query(
                """INSERT INTO exam_schedule (subject_id, grade_id, exam_type, exam_date, start_time, end_time, room, created_by)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s)""",
                (subject_id, grade_id, exam_type, exam_date, start_time or None, end_time or None, room or None, session['user_id'])
            )
            students = query(
                """SELECT s.user_id FROM students s
                   JOIN sections sec ON sec.id = s.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE s.status = 'Active' AND g.id = %s AND s.school_id = %s AND g.school_id = %s""",
                (grade_id, school_id, school_id), fetch=True
            )
            teachers = query("SELECT user_id FROM teachers WHERE school_id = %s", (school_id,), fetch=True)
            for item in students + teachers:
                _notify_school_user(
                    item['user_id'], f'New {exam_type} scheduled for grade {grade_id}',
                    'info', url_for('student.dashboard'), school_id
                )
            flash('Exam scheduled successfully.', 'success')
        else:
            flash('Please complete all required fields.', 'danger')
        return redirect(url_for('fa.exam_schedule'))

    exams = query(
        """SELECT es.*, s.subject_name, g.name as grade_name
           FROM exam_schedule es
           JOIN subjects s ON es.subject_id = s.id
           JOIN grades g ON es.grade_id = g.id
           WHERE g.school_id = %s AND s.grade_id = g.id
           ORDER BY es.exam_date ASC, es.start_time ASC""",
        (school_id,),
        fetch=True
    )
    grades = query("SELECT * FROM grades WHERE school_id = %s ORDER BY name", (school_id,), fetch=True)
    subjects = query(
        """SELECT s.* FROM subjects s JOIN grades g ON g.id = s.grade_id
           WHERE g.school_id = %s ORDER BY s.subject_name""",
        (school_id,), fetch=True
    )
    return render_template('fa/exam_schedule.html', exams=exams, grades=grades, subjects=subjects)


@fa_bp.route('/leave-requests')
@login_required(['FA'])
def leave_requests():
    school_id = session['school_id']
    requests = query(
        """SELECT la.*, s.name AS student_name, t.name AS teacher_name,
                  sec.name AS section_name, g.name AS grade_name
           FROM leave_applications la
           JOIN students s ON la.student_id = s.id
           JOIN users student_user
             ON student_user.id = s.user_id AND student_user.school_id = s.school_id
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           LEFT JOIN teachers t ON la.teacher_id = t.id AND t.school_id = s.school_id
           WHERE s.school_id = %s AND student_user.school_id = %s
             AND (la.reviewer_role = 'FA'
                  OR (la.reviewer_role = 'Principal' AND la.status = 'Approved'))
           ORDER BY la.created_at DESC""",
        (school_id, school_id),
        fetch=True
    ) or []
    return render_template('fa/leave_requests.html', requests=requests)


@fa_bp.route('/leave-requests/respond', methods=['POST'])
@login_required(['FA'])
def respond_leave_request():
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    leave_id = request.form.get('leave_id', type=int)
    action = request.form.get('action')
    note = request.form.get('response_note', '')
    if not leave_id or action not in {'approve', 'reject'}:
        flash('Leave request missing.', 'danger')
        return redirect(url_for('fa.leave_requests'))

    leave = query(
        """SELECT la.*, s.user_id, s.section_id, s.name AS student_name
           FROM leave_applications la
           JOIN students s ON s.id = la.student_id
           JOIN users student_user
             ON student_user.id = s.user_id AND student_user.school_id = s.school_id
           WHERE la.id = %s AND la.status = 'Pending'
             AND la.reviewer_role = 'FA'
             AND s.school_id = %s AND student_user.school_id = %s""",
        (leave_id, school_id, school_id),
        fetch_one=True
    )
    if not leave:
        flash('This leave request is no longer pending.', 'warning')
        return redirect(url_for('fa.leave_requests'))

    status = 'Approved' if action == 'approve' else 'Rejected'
    writes = [(
        """UPDATE leave_applications la
           SET status = %s, reviewed_by = %s, reviewed_at = NOW(), response_note = %s
           WHERE la.id = %s AND la.status = 'Pending' AND la.reviewer_role = 'FA'
             AND EXISTS (SELECT 1 FROM students s
                         WHERE s.id = la.student_id AND s.school_id = %s)""",
        (status, session['user_id'], note, leave_id, school_id)
    )]
    attendance_writes = []
    period_one_courses = []
    if status == 'Approved':
        attendance_writes, period_one_courses = approved_leave_attendance_effects(
            leave['student_id'], leave['section_id'], leave['from_date'], leave['to_date'], school_id
        )
        writes.extend(attendance_writes)

    if not transaction(writes):
        flash('Leave request could not be updated. No attendance changes were saved.', 'danger')
        return redirect(url_for('fa.leave_requests'))

    notify_school_user(
        leave['user_id'],
        school_id,
        f'Your leave application has been {status.lower()}.',
        'success' if status == 'Approved' else 'warning',
        url_for('student.leave')
    )
    for course in period_one_courses:
        notify_school_user(
            course['teacher_user_id'],
            school_id,
            f'{leave["student_name"]} has approved leave on '
            f'{course["leave_date"].strftime("%b %d, %Y")}.',
            'info',
            url_for('teacher.leave_requests')
        )
    if status == 'Approved' and not attendance_writes:
        flash('Leave approved, but no first-period timetable courses were found for those dates.', 'warning')
    else:
        flash('Leave request updated.', 'success')
    return redirect(url_for('fa.leave_requests'))
