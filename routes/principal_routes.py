from flask import Blueprint, abort, flash, redirect, request, session, url_for
from utils.mobile_responses import render_template
from datetime import date, timedelta
from database.connection import query, format_time, transaction
from routes.auth_routes import login_required
from routes.leave_workflow import (
    approved_leave_attendance_effects,
    notify_school_role,
    notify_school_user,
)

principal_bp = Blueprint('principal', __name__, url_prefix='/principal')

DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
PERIODS = list(range(1, 9))


def _int(value):
    return int(value) if value is not None else 0


def _pct(present, total):
    return round((present / total) * 100, 1) if total else 0


@principal_bp.route('/dashboard')
@login_required(['Principal'])
def dashboard():
    school_id = session.get('school_id', 1)
    today = date.today()
    today_name = today.strftime('%A')
    selected_section_id = request.args.get('section_id', type=int)

    # ------------------------------------------------------------------
    # Headline statistics
    # ------------------------------------------------------------------
    stats = {
        'students': query(
            "SELECT COUNT(*) as count FROM students WHERE school_id = %s AND status = 'Active'",
            (school_id,),
            fetch_one=True
        )['count'],
        'teachers': query("SELECT COUNT(*) as count FROM teachers WHERE school_id = %s", (school_id,), fetch_one=True)['count'],
        'sections': query("SELECT COUNT(*) as count FROM sections sec JOIN grades g ON sec.grade_id = g.id WHERE g.school_id = %s", (school_id,), fetch_one=True)['count'],
        'subjects': query("SELECT COUNT(*) as count FROM subjects sub JOIN grades g ON sub.grade_id = g.id WHERE g.school_id = %s", (school_id,), fetch_one=True)['count'],
        'grades': query("SELECT COUNT(*) as count FROM grades WHERE school_id = %s", (school_id,), fetch_one=True)['count'],
    }

    today_attendance = query(
        """SELECT COUNT(*) as total,
                  SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present,
                  SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END) as absent,
                  SUM(CASE WHEN a.status = 'Late' THEN 1 ELSE 0 END) as late,
                  SUM(CASE WHEN a.status = 'Leave' THEN 1 ELSE 0 END) as leave_count
           FROM attendance a
           JOIN students st ON a.student_id = st.id
           WHERE st.school_id = %s AND a.date = %s""",
        (school_id, today),
        fetch_one=True
    ) or {}
    present_today = _int(today_attendance.get('present'))
    absent_today = _int(today_attendance.get('absent'))
    late_today = _int(today_attendance.get('late'))
    leave_today = _int(today_attendance.get('leave_count'))
    total_today = _int(today_attendance.get('total'))
    stats['present_today'] = present_today
    stats['absent_today'] = absent_today
    stats['late_today'] = late_today
    stats['leave_today'] = leave_today
    stats['records_today'] = total_today
    stats['attendance_pct'] = _pct(present_today, total_today)
    stats['today_classes'] = query(
        """SELECT COUNT(*) as count FROM timetable tt
           JOIN sections sec ON sec.id = tt.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE tt.day = %s AND g.school_id = %s""",
        (today_name, school_id),
        fetch_one=True
    )['count']

    # ------------------------------------------------------------------
    # Sections with their subjects, assigned teachers and today's status
    # ------------------------------------------------------------------
    sections = query(
        """SELECT sec.id, sec.name as section_name, sec.capacity,
                  g.id as grade_id, g.name as grade_name,
                  (SELECT COUNT(*) FROM students stu
                   WHERE stu.section_id = sec.id AND stu.school_id = %s
                     AND stu.status = 'Active') as student_count
           FROM sections sec
           JOIN grades g ON sec.grade_id = g.id
           WHERE g.school_id = %s
           ORDER BY g.id, sec.name""",
        (school_id, school_id),
        fetch=True
    ) or []

    subject_assignments = query(
        """SELECT st.section_id, sub.id as subject_id, sub.subject_name, sub.type,
                  t.id as teacher_id, t.name as teacher_name,
                  CONCAT(g.name, ' - ', sec.name) as section_label
           FROM subject_teachers st
           JOIN subjects sub ON st.subject_id = sub.id
           JOIN teachers t ON st.teacher_id = t.id
           JOIN sections sec ON st.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE g.school_id = %s AND t.school_id = %s AND u.school_id = %s
           ORDER BY st.section_id, sub.subject_name""",
        (school_id, school_id, school_id),
        fetch=True
    ) or []
    subjects_by_section = {}
    for row in subject_assignments:
        subjects_by_section.setdefault(row['section_id'], []).append(row)

    today_by_section = query(
        """SELECT a.section_id, COUNT(*) as total,
                  SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present,
                  SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END) as absent
           FROM attendance a
           JOIN students st ON st.id = a.student_id
           JOIN sections sec ON sec.id = a.section_id AND sec.id = st.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.school_id = st.school_id
           WHERE a.date = %s AND st.school_id = %s
           GROUP BY a.section_id""",
        (today, school_id),
        fetch=True
    ) or []
    today_map = {row['section_id']: row for row in today_by_section}

    today_schedule = query(
        """SELECT tt.section_id, tt.period, tt.start_time, tt.end_time, tt.room_type,
                  sub.subject_name, t.name as teacher_name,
                  CONCAT(g.name, ' - ', sec.name) as section_label
           FROM timetable tt
           JOIN subjects sub ON tt.subject_id = sub.id
           JOIN teachers t ON tt.teacher_id = t.id
           JOIN sections sec ON tt.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE tt.day = %s AND g.school_id = %s AND t.school_id = %s
           ORDER BY tt.period, g.id, sec.name""",
        (today_name, school_id, school_id),
        fetch=True
    ) or []
    schedule_by_section = {}
    for slot in today_schedule:
        slot['start_time'] = format_time(slot.get('start_time'))
        slot['end_time'] = format_time(slot.get('end_time'))
        schedule_by_section.setdefault(slot['section_id'], []).append(slot)

    section_cards = []
    for section in sections:
        attendance = today_map.get(section['id'], {})
        present = _int(attendance.get('present'))
        total = _int(attendance.get('total'))
        section_cards.append({
            **section,
            'subjects': subjects_by_section.get(section['id'], []),
            'subject_count': len(subjects_by_section.get(section['id'], [])),
            'today_present': present,
            'today_absent': _int(attendance.get('absent')),
            'today_total': total,
            'today_pct': _pct(present, total),
            'capacity_pct': _pct(_int(section.get('student_count')), _int(section.get('capacity'))),
            'today_schedule': schedule_by_section.get(section['id'], []),
        })

    # ------------------------------------------------------------------
    # Weekly timetable for the selected section
    # ------------------------------------------------------------------
    timetable_sections = [
        {
            'id': section['id'],
            'label': f"{section['grade_name']} - {section['section_name']}",
        }
        for section in sections
    ]
    if not selected_section_id and timetable_sections:
        selected_section_id = timetable_sections[0]['id']

    selected_section = next(
        (card for card in section_cards if card['id'] == selected_section_id),
        None
    )
    if not selected_section and section_cards:
        selected_section = section_cards[0]
        selected_section_id = selected_section['id']
    weekly_rows = query(
        """SELECT tt.day, tt.period, tt.start_time, tt.end_time, tt.room_type,
                  sub.subject_name, t.name as teacher_name
           FROM timetable tt
           JOIN subjects sub ON tt.subject_id = sub.id
           JOIN teachers t ON tt.teacher_id = t.id
           JOIN sections sec ON sec.id = tt.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE tt.section_id = %s AND g.school_id = %s
           ORDER BY FIELD(tt.day, 'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'),
                    tt.period""",
        (selected_section_id, school_id),
        fetch=True
    ) or []
    weekly = {day: {} for day in DAYS}
    for slot in weekly_rows:
        slot['start_time'] = format_time(slot.get('start_time'))
        slot['end_time'] = format_time(slot.get('end_time'))
        weekly.setdefault(slot['day'], {})[slot['period']] = slot

    # ------------------------------------------------------------------
    # Attendance analytics (last 30 days)
    # ------------------------------------------------------------------
    section_comparison = query(
        """SELECT sec.id, g.name as grade_name, sec.name as section_name,
                  COUNT(a.id) as total_records,
                  SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present_count,
                  SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END) as absent_count,
                  ROUND(SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) / COUNT(a.id) * 100, 1) as avg_percentage
           FROM attendance a
           JOIN sections sec ON a.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id
           WHERE a.date >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)
             AND g.school_id = %s
           GROUP BY sec.id, g.id, g.name, sec.name
           ORDER BY g.id, sec.name""",
        (school_id,),
        fetch=True
    ) or []
    for row in section_comparison:
        row['total_records'] = _int(row['total_records'])
        row['present_count'] = _int(row['present_count'])
        row['absent_count'] = _int(row['absent_count'])

    subject_attendance = query(
        """SELECT g.name as grade_name, sec.name as section_name,
                  sub.subject_name, t.name as teacher_name,
                  COUNT(a.id) as total_records,
                  SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present_count,
                  SUM(CASE WHEN a.status = 'Absent' THEN 1 ELSE 0 END) as absent_count,
                  ROUND(SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) / COUNT(a.id) * 100, 1) as percentage
           FROM attendance a
           JOIN sections sec ON a.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id
           JOIN subjects sub ON a.subject_id = sub.id
           JOIN teachers t ON a.teacher_id = t.id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE a.date >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)
             AND g.school_id = %s AND t.school_id = %s AND u.school_id = %s
           GROUP BY sec.id, sub.id, g.id, g.name, sec.name, sub.subject_name, t.name
           ORDER BY g.id, sec.name, sub.subject_name""",
        (school_id, school_id, school_id),
        fetch=True
    ) or []
    for row in subject_attendance:
        row['total_records'] = _int(row['total_records'])
        row['present_count'] = _int(row['present_count'])
        row['absent_count'] = _int(row['absent_count'])

    trend_lookup = {
        row['date']: row
        for row in (query(
            """SELECT a.date, COUNT(*) as total,
                      SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present
               FROM attendance a
               JOIN students st ON st.id = a.student_id
               WHERE a.date >= DATE_SUB(CURDATE(), INTERVAL 29 DAY)
                 AND st.school_id = %s
               GROUP BY a.date""",
            (school_id,),
            fetch=True
        ) or [])
    }
    trend_data = []
    for offset in range(29, -1, -1):
        day = today - timedelta(days=offset)
        row = trend_lookup.get(day, {})
        total = _int(row.get('total'))
        present = _int(row.get('present'))
        # Sundays and holidays have no records; plotting them as 0% would make
        # the trend look like attendance collapsed every week.
        if not total:
            continue
        trend_data.append({
            'date': day.strftime('%b %d'),
            'total': total,
            'present': present,
            'pct': _pct(present, total),
        })

    # ------------------------------------------------------------------
    # Students, teachers and results
    # ------------------------------------------------------------------
    low_attendance = query(
        """SELECT s.name, s.student_system_id, s.roll_number,
                  sec.name as section_name, g.name as grade_name,
                  COUNT(a.id) as total_classes,
                  SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present_count,
                  ROUND(SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) / COUNT(a.id) * 100, 1) as percentage
           FROM students s
           JOIN sections sec ON s.section_id = sec.id
           JOIN grades g ON sec.grade_id = g.id
           JOIN attendance a ON s.id = a.student_id
           WHERE s.status = 'Active' AND s.school_id = %s
           GROUP BY s.id, s.name, s.student_system_id, s.roll_number, g.id, g.name, sec.name
           HAVING ROUND(AVG(CASE WHEN a.status = 'Present' THEN 100.0 ELSE 0 END), 1) < 75
           ORDER BY percentage ASC, s.name
           LIMIT 30""",
        (school_id,),
        fetch=True
    ) or []

    subject_performance = query(
        """SELECT s.subject_name, g.name as grade_name,
                  COUNT(r.id) as exam_count,
                  ROUND(AVG(r.marks_obtained / NULLIF(r.total_marks,0) * 100), 1) as avg_percentage
           FROM results r
           JOIN subjects s ON r.subject_id = s.id
           JOIN grades g ON s.grade_id = g.id
           WHERE g.school_id = %s
           GROUP BY s.id, s.subject_name, g.id, g.name
           ORDER BY avg_percentage DESC""",
        (school_id,),
        fetch=True
    ) or []

    teacher_attendance = {
        row['id']: row
        for row in (query(
            """SELECT t.id,
                      COUNT(ta.id) as days_recorded,
                      SUM(CASE WHEN ta.status = 'Present' THEN 1 ELSE 0 END) as present_days,
                      SUM(CASE WHEN ta.status = 'Absent' THEN 1 ELSE 0 END) as absent_days,
                      SUM(CASE WHEN ta.status = 'Late' THEN 1 ELSE 0 END) as late_days,
                      ROUND(SUM(CASE WHEN ta.status = 'Present' THEN 1 ELSE 0 END) / COUNT(ta.id) * 100, 1) as attendance_pct
               FROM teachers t
               LEFT JOIN teacher_attendance ta ON t.id = ta.teacher_id
                   AND ta.date >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)
               WHERE t.school_id = %s
               GROUP BY t.id""",
            (school_id,),
            fetch=True
        ) or [])
    }

    teachers = query(
        """SELECT t.id, t.name, t.subject, t.phone, t.email, t.qualification
           FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE t.school_id = %s AND u.school_id = %s
           ORDER BY t.name""",
        (school_id, school_id),
        fetch=True
    ) or []
    for teacher in teachers:
        summary = teacher_attendance.get(teacher['id'], {})
        teacher['days_recorded'] = _int(summary.get('days_recorded'))
        teacher['present_days'] = _int(summary.get('present_days'))
        teacher['absent_days'] = _int(summary.get('absent_days'))
        teacher['late_days'] = _int(summary.get('late_days'))
        teacher['attendance_pct'] = summary.get('attendance_pct')
        teacher['classes'] = [
            row for row in subject_assignments if row['teacher_id'] == teacher['id']
        ]
        teacher['class_count'] = len(teacher['classes'])

    all_students = query(
        """SELECT s.id, s.name, s.student_system_id, s.roll_number,
                  sec.name as section_name, g.name as grade_name,
                  COALESCE(stats.total_records, 0) as total_records,
                  COALESCE(stats.present_records, 0) as present_records,
                  stats.percentage
           FROM students s
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           LEFT JOIN (
               SELECT a.student_id, COUNT(*) as total_records,
                      SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) as present_records,
                      ROUND(SUM(CASE WHEN a.status = 'Present' THEN 1 ELSE 0 END) / COUNT(*) * 100, 1) as percentage
               FROM attendance a
               JOIN students attended_student
                 ON attended_student.id = a.student_id
                AND attended_student.school_id = %s
               GROUP BY a.student_id
           ) stats ON stats.student_id = s.id
           WHERE s.status = 'Active' AND s.school_id = %s
           ORDER BY g.id, sec.name, s.roll_number""",
        (school_id, school_id),
        fetch=True
    ) or []
    for student in all_students:
        student['total_records'] = _int(student['total_records'])
        student['present_records'] = _int(student['present_records'])
        student['percentage'] = student['percentage'] or 0

    today_attendance_records = query(
        """SELECT a.id, a.date, a.status, a.attendance_duration, a.marked_at,
                  s.id AS student_id, s.name AS student_name,
                  s.student_system_id, s.roll_number,
                  sec.name AS section_name, g.name AS grade_name,
                  sub.subject_name, t.name AS teacher_name
           FROM attendance a
           JOIN students s ON s.id = a.student_id
           JOIN sections sec ON sec.id = a.section_id AND sec.id = s.section_id
           JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
           LEFT JOIN subjects sub ON sub.id = a.subject_id
           LEFT JOIN teachers t ON t.id = a.teacher_id AND t.school_id = s.school_id
           WHERE a.date = %s AND s.school_id = %s
           ORDER BY g.id, sec.name, s.roll_number, a.marked_at""",
        (today, school_id),
        fetch=True
    ) or []

    return render_template(
        'principal/dashboard.html',
        stats=stats,
        today=today,
        today_name=today_name,
        section_cards=section_cards,
        timetable_sections=timetable_sections,
        selected_section_id=selected_section_id,
        selected_section=selected_section,
        weekly=weekly,
        days=DAYS,
        periods=PERIODS,
        today_schedule=today_schedule,
        section_comparison=section_comparison,
        subject_attendance=subject_attendance,
        trend_data=trend_data,
        low_attendance=low_attendance,
        subject_performance=subject_performance,
        teachers=teachers,
        all_students=all_students,
        today_attendance_records=today_attendance_records,
        all_teachers=teachers,
    )


@principal_bp.route('/leave-requests')
@login_required(['Principal'])
def leave_requests():
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    applications = query(
        """SELECT la.*, s.name AS student_name, s.user_id, s.section_id,
                  sec.name AS section_name, g.name AS grade_name
           FROM leave_applications la
           JOIN students s ON s.id = la.student_id
           JOIN users student_user
             ON student_user.id = s.user_id AND student_user.school_id = s.school_id
           LEFT JOIN sections sec ON sec.id = s.section_id
           LEFT JOIN grades g ON g.id = sec.grade_id
           WHERE s.school_id = %s AND student_user.school_id = %s
             AND la.reviewer_role = 'Principal'
           ORDER BY (la.status = 'Pending') DESC, la.created_at DESC""",
        (school_id, school_id),
        fetch=True
    ) or []
    return render_template('principal/leave_requests.html', applications=applications)


@principal_bp.route('/leave-requests/respond', methods=['POST'])
@login_required(['Principal'])
def respond_leave_request():
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    leave_id = request.form.get('leave_id', type=int)
    action = request.form.get('action')
    note = request.form.get('response_note', '').strip()
    if not leave_id or action not in {'approve', 'reject'}:
        flash('Leave request missing.', 'danger')
        return redirect(url_for('principal.leave_requests'))

    leave = query(
        """SELECT la.*, s.user_id, s.section_id, s.name AS student_name
           FROM leave_applications la
           JOIN students s ON s.id = la.student_id
           JOIN users student_user
             ON student_user.id = s.user_id AND student_user.school_id = s.school_id
           WHERE la.id = %s AND la.status = 'Pending'
             AND la.reviewer_role = 'Principal'
             AND s.school_id = %s AND student_user.school_id = %s""",
        (leave_id, school_id, school_id),
        fetch_one=True
    )
    if not leave:
        flash('This leave request is no longer pending.', 'warning')
        return redirect(url_for('principal.leave_requests'))

    status = 'Approved' if action == 'approve' else 'Rejected'
    writes = [(
        """UPDATE leave_applications la
           SET status = %s, reviewed_by = %s, reviewed_at = NOW(), response_note = %s
           WHERE la.id = %s AND la.status = 'Pending'
             AND la.reviewer_role = 'Principal'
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
        return redirect(url_for('principal.leave_requests'))

    notify_school_user(
        leave['user_id'],
        school_id,
        f'Your leave application has been {status.lower()} by the Principal.',
        'success' if status == 'Approved' else 'warning',
        url_for('student.leave')
    )
    if status == 'Approved':
        notify_school_role(
            school_id,
            'FA',
            f'{leave["student_name"]} has an approved leave from '
            f'{leave["from_date"]} to {leave["to_date"]}.',
            'info',
            url_for('fa.leave_requests')
        )
        for course in period_one_courses:
            notify_school_user(
                course['teacher_user_id'],
                school_id,
                f'{leave["student_name"]} has an approved leave on '
                f'{course["leave_date"].strftime("%b %d, %Y")}.',
                'info',
                url_for('teacher.leave_requests')
            )

    if status == 'Approved' and not attendance_writes:
        flash('Leave approved, but no first-period timetable courses were found for those dates.', 'warning')
    else:
        flash('Leave request updated.', 'success')
    return redirect(url_for('principal.leave_requests'))
