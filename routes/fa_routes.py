from flask import Blueprint, render_template, request, redirect, url_for, flash, session, jsonify, abort
from datetime import datetime, date
from database.connection import query, transaction, normalize_month_key
from routes.auth_routes import login_required


def get_fee_months():
    months = []
    for i in range(12):
        m = date.today().replace(day=1)
        months.append((m.month, m.year))
        m = m.replace(month=m.month + 1)
    return months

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
        'pending_requests': query("SELECT COUNT(*) as count FROM class_requests cr JOIN grades g ON cr.grade_id = g.id WHERE g.school_id = %s AND cr.status = 'Pending'", (school_id,), fetch_one=True)['count']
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
    
    return render_template('fa/dashboard.html', stats=stats, teacher_attendance=teacher_attendance, today=today)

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
            "SELECT id, username FROM users WHERE school_id = %s AND user_type = 'Teacher' AND is_active = 1",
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
        teacher_id = request.form.get('teacher_id')
        subject_id = request.form.get('subject_id')
        section_ids = request.form.getlist('section_ids')
        
        if teacher_id and subject_id and section_ids:
            valid_teacher = query(
                "SELECT id FROM teachers WHERE id = %s AND school_id = %s",
                (teacher_id, school_id), fetch_one=True
            )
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
            
            # Notify teacher
            teacher = query(
                "SELECT user_id FROM teachers WHERE id = %s AND school_id = %s",
                (teacher_id, school_id), fetch_one=True
            )
            if teacher:
                _notify_school_user(
                    teacher['user_id'], 'Your course assignments have been updated.', 'info',
                    url_for('teacher.dashboard'), school_id
                )
            
            flash('Courses assigned successfully.', 'success')
            _log_school_activity(session['user_id'], 'ASSIGN_COURSES', f'Assigned subject {subject_id} to teacher {teacher_id}', school_id)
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
           WHERE g.school_id = %s AND t.school_id = %s
           ORDER BY t.name, g.name, sec.name, s.subject_name""",
        (school_id, school_id),
        fetch=True
    )
    
    return render_template('fa/assign_courses.html', teachers=teachers, subjects=subjects, sections=sections, current_assignments=current_assignments)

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
    flash('Assignment removed.', 'success')
    _log_school_activity(session['user_id'], 'REMOVE_ASSIGNMENT', f'Removed assignment {assignment_id}', school_id)
    return redirect(url_for('fa.assign_courses'))

@fa_bp.route('/timetable', methods=['GET', 'POST'])
@login_required(['FA'])
def timetable():
    school_id = session['school_id']
    if request.method == 'POST':
        action = request.form.get('action')
        
        if action == 'add':
            section_id = request.form.get('section_id', type=int)
            subject_id = request.form.get('subject_id', type=int)
            teacher_id = request.form.get('teacher_id', type=int)
            day = request.form.get('day')
            period = request.form.get('period', type=int)
            start_time = request.form.get('start_time')
            end_time = request.form.get('end_time')
            room_type = request.form.get('room_type', 'Classroom')
            valid_days = {'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'}

            if not all([section_id, subject_id, teacher_id, day, period, start_time, end_time]) \
                    or day not in valid_days or not 1 <= period <= 8:
                flash('Choose a section, subject, teacher, day, period and times.', 'danger')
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

            query(
                """INSERT INTO timetable (section_id, subject_id, teacher_id, day, period, start_time, end_time, room_type)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s)""",
                (section_id, subject_id, teacher_id, day, period, start_time, end_time, room_type)
            )
            flash('Timetable slot added.', 'success')
            _log_school_activity(session['user_id'], 'TIMETABLE_ADD', f'Added timetable for section {section_id}', school_id)
            
        elif action == 'delete':
            slot_id = request.form.get('slot_id')
            query(
                """DELETE tt FROM timetable tt
                   JOIN sections sec ON sec.id = tt.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   WHERE tt.id = %s AND g.school_id = %s""",
                (slot_id, school_id)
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
    
    days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
    
    return render_template(
        'fa/timetable.html',
        timetable=timetable_data,
        sections=sections,
        subjects=subjects,
        teachers=teachers,
        days=days,
        selected_section_id=selected_section_id,
    )

@fa_bp.route('/class-requests', methods=['GET', 'POST'])
@login_required(['FA'])
def class_requests():
    school_id = session['school_id']
    fa_record = query(
        """SELECT fa.id FROM fa JOIN users u ON u.id = fa.user_id
           WHERE fa.user_id = %s AND u.school_id = %s""",
        (session['user_id'], school_id), fetch_one=True
    )
    fa_id = fa_record['id'] if fa_record else None
    
    if request.method == 'POST':
        action = request.form.get('action')
        request_id = request.form.get('request_id')
        
        if action == 'approve':
            req = query(
                """SELECT cr.* FROM class_requests cr
                   JOIN grades g ON g.id = cr.grade_id
                   JOIN sections sec ON sec.id = cr.section_id AND sec.grade_id = g.id
                   JOIN subjects sub ON sub.id = cr.subject_id AND sub.grade_id = g.id
                   JOIN teachers t ON t.id = cr.teacher_id
                   WHERE cr.id = %s AND g.school_id = %s AND t.school_id = %s""",
                (request_id, school_id, school_id), fetch_one=True
            )
            if req:
                query(
                    """UPDATE class_requests cr
                       SET status = 'Approved', reviewed_at = NOW(), reviewed_by_fa_id = %s
                       WHERE cr.id = %s AND EXISTS
                         (SELECT 1 FROM grades g WHERE g.id = cr.grade_id AND g.school_id = %s)""",
                    (fa_id, request_id, school_id)
                )
                
                # Assign teacher to subject
                query(
                    """INSERT INTO subject_teachers (teacher_id, subject_id, section_id, assigned_by)
                       VALUES (%s, %s, %s, %s)
                       ON DUPLICATE KEY UPDATE assigned_by = %s, assigned_at = NOW()""",
                    (req['teacher_id'], req['subject_id'], req['section_id'], session['user_id'], session['user_id'])
                )
                
                # Notify teacher
                teacher = query(
                    "SELECT user_id FROM teachers WHERE id = %s AND school_id = %s",
                    (req['teacher_id'], school_id), fetch_one=True
                )
                if teacher:
                    _notify_school_user(
                        teacher['user_id'], f'Your class request for {req["class_name"]} has been approved.',
                        'success', url_for('teacher.dashboard'), school_id
                    )
                
                # Notify IT Admin
                admin_users = query(
                    "SELECT user_id FROM users WHERE user_type = 'IT_Admin' AND school_id = %s",
                    (school_id,), fetch=True
                )
                for admin in admin_users:
                    _notify_school_user(
                        admin['user_id'], f'Class request approved: {req["class_name"]} assigned.',
                        'info', url_for('admin.dashboard'), school_id
                    )
                
                flash('Request approved and teacher assigned.', 'success')
                
        elif action == 'reject':
            reason = request.form.get('reason', '')
            query(
                """UPDATE class_requests cr
                   SET status = 'Rejected', fa_response_note = %s, reviewed_at = NOW(), reviewed_by_fa_id = %s
                   WHERE cr.id = %s AND EXISTS
                     (SELECT 1 FROM grades g WHERE g.id = cr.grade_id AND g.school_id = %s)""",
                (reason, fa_id, request_id, school_id)
            )
            
            req = query(
                """SELECT cr.* FROM class_requests cr
                   JOIN grades g ON g.id = cr.grade_id
                   JOIN sections sec ON sec.id = cr.section_id AND sec.grade_id = g.id
                   JOIN subjects sub ON sub.id = cr.subject_id AND sub.grade_id = g.id
                   JOIN teachers t ON t.id = cr.teacher_id
                   WHERE cr.id = %s AND g.school_id = %s AND t.school_id = %s""",
                (request_id, school_id, school_id), fetch_one=True
            )
            if req:
                teacher = query(
                    "SELECT user_id FROM teachers WHERE id = %s AND school_id = %s",
                    (req['teacher_id'], school_id), fetch_one=True
                )
                if teacher:
                    _notify_school_user(
                        teacher['user_id'], f'Your class request for {req["class_name"]} was rejected. Reason: {reason}',
                        'danger', url_for('teacher.dashboard'), school_id
                    )
            
            flash('Request rejected.', 'warning')
        
        _log_school_activity(
            session['user_id'], f'CLASS_REQUEST_{action.upper()}',
            f'Request {request_id} {action}d', school_id
        )
        return redirect(url_for('fa.class_requests'))
    
    # GET
    requests = query(
        """SELECT cr.*, t.name as teacher_name, g.name as grade_name, sec.name as section_name, s.subject_name
           FROM class_requests cr
           JOIN teachers t ON cr.teacher_id = t.id
           JOIN grades g ON cr.grade_id = g.id
           JOIN sections sec ON cr.section_id = sec.id
           JOIN subjects s ON cr.subject_id = s.id
           WHERE g.school_id = %s AND t.school_id = %s
             AND sec.grade_id = g.id AND s.grade_id = g.id
           ORDER BY cr.requested_at DESC""",
        (school_id, school_id),
        fetch=True
    )
    
    return render_template('fa/class_requests.html', requests=requests)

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
           GROUP BY sec.id
           ORDER BY g.name, sec.name""",
        (school_id,),
        fetch=True
    )

    return render_template('fa/reports.html', report=report)


@fa_bp.route('/fees', methods=['GET', 'POST'])
@login_required(['FA'])
def fees():
    school_id = session['school_id']
    raw_month = request.args.get('month') or date.today().strftime('%b %Y')
    month_key = normalize_month_key(raw_month)
    grade_id = request.args.get('grade_id', type=int)
    section_id = request.args.get('section_id', type=int)

    grades = query("SELECT * FROM grades WHERE school_id = %s ORDER BY name", (school_id,), fetch=True)
    sections = query(
        """SELECT sec.* FROM sections sec JOIN grades g ON g.id = sec.grade_id
           WHERE g.school_id = %s ORDER BY sec.name""",
        (school_id,), fetch=True
    )

    fee_structure = query(
        """SELECT fs.*, g.name as grade_name FROM fee_structure fs
           JOIN grades g ON fs.grade_id = g.id
           WHERE g.school_id = %s
           ORDER BY g.name""",
        (school_id,),
        fetch=True
    )

    if request.method == 'POST' and request.form.get('action') == 'mark-paid':
        student_id = request.form.get('student_id', type=int)
        month_year_input = request.form.get('month_year')
        if student_id and month_year_input:
            month_key_save = normalize_month_key(month_year_input)
            student = query(
                "SELECT id, name, user_id FROM students WHERE id = %s AND school_id = %s",
                (student_id, school_id), fetch_one=True
            )
            if not student:
                flash('Student not found.', 'danger')
                return redirect(url_for('fa.fees', month=raw_month, grade_id=grade_id, section_id=section_id))
            fa_record = query(
                """SELECT fa.id FROM fa JOIN users u ON u.id = fa.user_id
                   WHERE fa.user_id = %s AND u.school_id = %s""",
                (session['user_id'], school_id), fetch_one=True
            )
            fa_id = fa_record['id'] if fa_record else None
            query(
                """INSERT INTO student_fees (student_id, month_year, status, marked_by_fa_id, marked_at)
                   VALUES (%s, %s, 'Paid', %s, NOW())
                   ON DUPLICATE KEY UPDATE status = 'Paid', marked_by_fa_id = VALUES(marked_by_fa_id), marked_at = NOW()""",
                (student_id, month_key_save, fa_id)
            )
            if student and student.get('user_id'):
                _notify_school_user(
                    student['user_id'], f'Your fee for {month_year_input} is marked as paid',
                    'success', url_for('student.fees'), school_id
                )
            flash('Fee marked as paid.', 'success')
            return redirect(url_for('fa.fees', month=raw_month, grade_id=grade_id, section_id=section_id))

    month_rows = query(
        """SELECT sf.*, s.name, s.roll_number, sec.name as section_name, g.name as grade_name
           FROM student_fees sf
           JOIN students s ON sf.student_id = s.id
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           WHERE s.school_id = %s AND sf.month_year IN (%s, %s)""",
        (school_id, month_key, raw_month),
        fetch=True
    ) if raw_month else []

    students = query(
        """SELECT s.*, sec.name as section_name, g.name as grade_name,
              COALESCE(fs.amount, 0) as fee_amount,
              COALESCE(sf.status, 'Unpaid') as fee_status,
              sf.month_year, sf.marked_at
           FROM students s
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id AND g.school_id = s.school_id
           LEFT JOIN fee_structure fs ON fs.grade_id = g.id
           LEFT JOIN student_fees sf ON sf.student_id = s.id AND sf.month_year IN (%s, %s)
           WHERE s.school_id = %s AND s.status = 'Active'""",
        (month_key, raw_month, school_id),
        fetch=True
    )

    if grade_id:
        grade_section_ids = [row['id'] for row in query(
            """SELECT sec.id FROM sections sec JOIN grades g ON g.id = sec.grade_id
               WHERE sec.grade_id = %s AND g.school_id = %s""",
            (grade_id, school_id), fetch=True
        )]
        if not grade_section_ids:
            students = []
        students = [stu for stu in students if stu.get('section_id') in grade_section_ids]
    if section_id:
        students = [stu for stu in students if stu.get('section_id') == section_id]

    total_collected = sum(float((stu.get('fee_amount') or 0)) for stu in students if (stu.get('fee_status') or '').lower() == 'paid')
    paid_count = sum(1 for stu in students if (stu.get('fee_status') or '').lower() == 'paid')
    pending_count = len(students) - paid_count

    return render_template('fa/fees.html', grades=grades, sections=sections, fee_structure=fee_structure,
                         students=students, selected_month=raw_month, grade_id=grade_id,
                         section_id=section_id, total_collected=total_collected,
                         paid_count=paid_count, pending_count=pending_count)


@fa_bp.route('/fees/mark-paid', methods=['POST'])
@login_required(['FA'])
def mark_fee_paid():
    school_id = session['school_id']
    student_id = request.form.get('student_id', type=int)
    month_year_input = request.form.get('month_year')
    if not student_id or not month_year_input:
        flash('Student and month are required.', 'danger')
        return redirect(url_for('fa.fees'))
    month_key_save = normalize_month_key(month_year_input)
    student = query(
        "SELECT id, name, user_id FROM students WHERE id = %s AND school_id = %s",
        (student_id, school_id), fetch_one=True
    )
    if not student:
        flash('Student not found.', 'danger')
        return redirect(url_for('fa.fees'))
    fa_record = query(
        """SELECT fa.id FROM fa JOIN users u ON u.id = fa.user_id
           WHERE fa.user_id = %s AND u.school_id = %s""",
        (session['user_id'], school_id), fetch_one=True
    )
    fa_id = fa_record['id'] if fa_record else None
    query(
        """INSERT INTO student_fees (student_id, month_year, status, marked_by_fa_id, marked_at)
           VALUES (%s, %s, 'Paid', %s, NOW())
           ON DUPLICATE KEY UPDATE status = 'Paid', marked_by_fa_id = VALUES(marked_by_fa_id), marked_at = NOW()""",
        (student_id, month_key_save, fa_id)
    )
    if student and student.get('user_id'):
        _notify_school_user(
            student['user_id'], f'Your fee for {month_year_input} is marked as paid',
            'success', url_for('student.fees'), school_id
        )
    flash('Fee status updated.', 'success')
    return redirect(url_for('fa.fees', month=month_year_input))


@fa_bp.route('/fees/set-structure', methods=['POST'])
@login_required(['FA'])
def set_fee_structure():
    school_id = session['school_id']
    grade_id = request.form.get('grade_id', type=int)
    amount = request.form.get('amount', type=float) or 0
    if not grade_id:
        flash('Grade is required.', 'danger')
        return redirect(url_for('fa.fees'))
    grade = query("SELECT id FROM grades WHERE id = %s AND school_id = %s", (grade_id, school_id), fetch_one=True)
    if not grade:
        flash('Grade not found.', 'danger')
        return redirect(url_for('fa.fees'))
    query(
        """INSERT INTO fee_structure (grade_id, amount, created_by)
           VALUES (%s, %s, %s)
           ON DUPLICATE KEY UPDATE amount = VALUES(amount)""",
        (grade_id, amount, session.get('user_id'))
    )
    flash('Fee structure updated.', 'success')
    return redirect(url_for('fa.fees'))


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
        """SELECT la.*, s.name as student_name, t.name as teacher_name, sec.name as section_name, g.name as grade_name
           FROM leave_applications la
           JOIN students s ON la.student_id = s.id
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           LEFT JOIN teachers t ON la.teacher_id = t.id
           WHERE s.school_id = %s
           ORDER BY la.created_at DESC""",
        (school_id,),
        fetch=True
    )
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
        """SELECT la.*, s.user_id, s.section_id
           FROM leave_applications la
           JOIN students s ON s.id = la.student_id
           WHERE la.id = %s AND la.status = 'Pending' AND s.school_id = %s""",
        (leave_id, school_id),
        fetch_one=True
    )
    if not leave:
        flash('This leave request is no longer pending.', 'warning')
        return redirect(url_for('fa.leave_requests'))

    status = 'Approved' if action == 'approve' else 'Rejected'
    writes = [(
        """UPDATE leave_applications la
           SET status = %s, reviewed_by = %s, reviewed_at = NOW(), response_note = %s
           WHERE la.id = %s AND la.status = 'Pending'
             AND EXISTS (SELECT 1 FROM students s
                         WHERE s.id = la.student_id AND s.school_id = %s)""",
        (status, session['user_id'], note, leave_id, school_id)
    )]
    attendance_writes = []
    if status == 'Approved':
        attendance_writes = approved_leave_attendance_queries(
            leave['student_id'], leave['section_id'], leave['from_date'], leave['to_date'], school_id
        )
        writes.extend(attendance_writes)

    if not transaction(writes):
        flash('Leave request could not be updated. No attendance changes were saved.', 'danger')
        return redirect(url_for('fa.leave_requests'))

    _notify_school_user(
        leave['user_id'],
        f'Your leave application has been {status.lower()}.',
        'success' if status == 'Approved' else 'warning',
        url_for('student.leave'),
        school_id
    )
    if status == 'Approved' and not attendance_writes:
        flash('Leave approved, but no subject assignments were found to update attendance.', 'warning')
    else:
        flash('Leave request updated.', 'success')
    return redirect(url_for('fa.leave_requests'))


def _school_scoped_leave_attendance_queries(student_id, section_id, from_date, to_date, school_id):
    """Build leave attendance upserts only for courses belonging to this school."""
    if not section_id:
        return []
    if isinstance(from_date, datetime):
        from_date = from_date.date()
    elif not isinstance(from_date, date):
        from_date = date.fromisoformat(str(from_date))
    if isinstance(to_date, datetime):
        to_date = to_date.date()
    elif not isinstance(to_date, date):
        to_date = date.fromisoformat(str(to_date))
    if to_date < from_date:
        raise ValueError('Leave end date precedes start date.')
    assigned_courses = query(
        """SELECT DISTINCT st.subject_id, st.teacher_id
           FROM subject_teachers st
           JOIN sections sec ON sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id
           JOIN teachers t ON t.id = st.teacher_id
           JOIN students s ON s.section_id = sec.id
           WHERE st.section_id = %s AND s.id = %s
             AND g.school_id = %s AND t.school_id = %s AND s.school_id = %s""",
        (section_id, student_id, school_id, school_id, school_id), fetch=True
    ) or []
    writes = []
    current_date = from_date
    while current_date <= to_date:
        for course in assigned_courses:
            writes.append((
                """INSERT INTO attendance
                   (student_id, section_id, subject_id, teacher_id, date, status)
                   SELECT s.id, sec.id, %s, t.id, %s, 'Leave'
                   FROM students s
                   JOIN sections sec ON sec.id = s.section_id
                   JOIN grades g ON g.id = sec.grade_id
                   JOIN teachers t ON t.id = %s
                   WHERE s.id = %s AND sec.id = %s AND s.school_id = %s
                     AND g.school_id = %s AND t.school_id = %s
                   ON DUPLICATE KEY UPDATE status = 'Leave', marked_at = NOW()""",
                (
                    course['subject_id'], current_date.isoformat(), course['teacher_id'],
                    student_id, section_id, school_id, school_id, school_id
                )
            ))
        from datetime import timedelta
        current_date += timedelta(days=1)
    return writes

# Backwards-compatible helper name used by workflow tests and legacy callers.
approved_leave_attendance_queries = _school_scoped_leave_attendance_queries