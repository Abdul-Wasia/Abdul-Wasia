from datetime import date, datetime, timedelta

from database.connection import query


DEFAULT_SCHOOL_LEAVE_POLICY = {
    'student_fa_threshold_days': 2,
    'permanent_teacher_annual_days': 20,
    'contract_teacher_annual_days': 10,
}


def load_school_leave_policy(school_id, query_fn=None):
    policy_query = query if query_fn is None else query_fn
    configured_policy = policy_query(
        """SELECT student_fa_threshold_days, permanent_teacher_annual_days,
                  contract_teacher_annual_days
           FROM school_leave_policies
           WHERE school_id = %s""",
        (school_id,),
        fetch_one=True
    ) or {}
    policy = {}
    for key, default in DEFAULT_SCHOOL_LEAVE_POLICY.items():
        value = configured_policy.get(key)
        policy[key] = int(default if value is None else value)
    return policy


def _as_date(value):
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    return date.fromisoformat(str(value))


def first_period_leave_courses(section_id, from_date, to_date, school_id):
    """Return period-one courses, expanded to the dates in a leave request."""
    if not section_id or not school_id:
        return []

    from_date = _as_date(from_date)
    to_date = _as_date(to_date)
    if to_date < from_date:
        raise ValueError('Leave end date precedes start date.')

    courses = query(
        """SELECT DISTINCT tt.day, tt.subject_id, tt.teacher_id,
                  teacher_user.id AS teacher_user_id, teacher.name AS teacher_name,
                  sub.subject_name, sec.name AS section_name, g.name AS grade_name
           FROM timetable tt
           JOIN subject_teachers st
             ON st.section_id = tt.section_id
            AND st.subject_id = tt.subject_id
            AND st.teacher_id = tt.teacher_id
           JOIN teachers teacher
             ON teacher.id = tt.teacher_id
            AND teacher.school_id = %s
           JOIN users teacher_user
             ON teacher_user.id = teacher.user_id
            AND teacher_user.school_id = teacher.school_id
           JOIN sections sec
             ON sec.id = tt.section_id
           JOIN grades g
             ON g.id = sec.grade_id
            AND g.school_id = teacher.school_id
           JOIN subjects sub
             ON sub.id = tt.subject_id
            AND sub.grade_id = g.id
           WHERE tt.section_id = %s
             AND tt.period = 1
           ORDER BY tt.day""",
        (school_id, section_id),
        fetch=True
    ) or []
    courses_by_day = {}
    for course in courses:
        courses_by_day.setdefault(course['day'], course)

    selected_courses = []
    current_date = from_date
    while current_date <= to_date:
        course = courses_by_day.get(current_date.strftime('%A'))
        if course:
            selected_courses.append(dict(course, leave_date=current_date))
        current_date += timedelta(days=1)
    return selected_courses


def approved_leave_attendance_effects(student_id, section_id, from_date, to_date, school_id):
    """Return period-one attendance upserts and their teacher notification targets."""
    courses = first_period_leave_courses(section_id, from_date, to_date, school_id)
    writes = []
    for course in courses:
        writes.append((
            """INSERT INTO attendance
               (student_id, section_id, subject_id, teacher_id, date, status)
               SELECT stu.id, sec.id, sub.id, t.id, %s, 'Leave'
               FROM students stu
               JOIN users student_user
                 ON student_user.id = stu.user_id
                AND student_user.school_id = stu.school_id
               JOIN sections sec
                 ON sec.id = stu.section_id
               JOIN grades g
                 ON g.id = sec.grade_id
                AND g.school_id = stu.school_id
               JOIN subjects sub
                 ON sub.id = %s
                AND sub.grade_id = g.id
               JOIN teachers t
                 ON t.id = %s
                AND t.school_id = stu.school_id
               JOIN users teacher_user
                 ON teacher_user.id = t.user_id
                AND teacher_user.school_id = t.school_id
               JOIN subject_teachers st
                 ON st.section_id = sec.id
                AND st.subject_id = sub.id
                AND st.teacher_id = t.id
               WHERE stu.id = %s
                 AND sec.id = %s
                 AND stu.school_id = %s
                 AND student_user.school_id = %s
                 AND teacher_user.school_id = %s
               ON DUPLICATE KEY UPDATE status = 'Leave',
                   attendance_duration = 'FullDay', attendance_notes = NULL,
                   marked_at = NOW()""",
            (
                course['leave_date'].isoformat(),
                course['subject_id'],
                course['teacher_id'],
                student_id,
                section_id,
                school_id,
                school_id,
                school_id
            )
        ))
    return writes, courses


def approved_leave_attendance_queries(student_id, section_id, from_date, to_date, school_id):
    """Build the attendance upserts for a newly approved leave request."""
    writes, _ = approved_leave_attendance_effects(
        student_id, section_id, from_date, to_date, school_id
    )
    return writes


def teacher_is_first_period_for_leave(teacher_id, section_id, from_date, to_date, school_id):
    if not teacher_id or not section_id or not school_id:
        return False

    from_date = _as_date(from_date)
    to_date = _as_date(to_date)
    if to_date < from_date:
        raise ValueError('Leave end date precedes start date.')
    leave_days = set()
    current_date = from_date
    while current_date <= to_date:
        leave_days.add(current_date.strftime('%A'))
        current_date += timedelta(days=1)

    scheduled_days = query(
        """SELECT DISTINCT tt.day
           FROM timetable tt
           JOIN subject_teachers st
             ON st.section_id = tt.section_id
            AND st.subject_id = tt.subject_id
            AND st.teacher_id = tt.teacher_id
           JOIN teachers teacher
             ON teacher.id = tt.teacher_id
            AND teacher.school_id = %s
           JOIN users teacher_user
             ON teacher_user.id = teacher.user_id
            AND teacher_user.school_id = teacher.school_id
           JOIN sections sec
             ON sec.id = tt.section_id
           JOIN grades g
             ON g.id = sec.grade_id
            AND g.school_id = teacher.school_id
           JOIN subjects sub
             ON sub.id = tt.subject_id
            AND sub.grade_id = g.id
           WHERE tt.teacher_id = %s
             AND tt.section_id = %s
             AND tt.period = 1""",
        (school_id, teacher_id, section_id),
        fetch=True
    ) or []
    return any(scheduled_day['day'] in leave_days for scheduled_day in scheduled_days)


def notify_school_user(user_id, school_id, message, notification_type, link):
    return query(
        """INSERT INTO notifications (user_id, message, type, link)
           SELECT id, %s, %s, %s
           FROM users
           WHERE id = %s AND school_id = %s AND is_active = 1""",
        (message, notification_type, link, user_id, school_id)
    )


def notify_school_role(school_id, role, message, notification_type, link):
    return query(
        """INSERT INTO notifications (user_id, message, type, link)
           SELECT DISTINCT u.id, %s, %s, %s
           FROM users u
           WHERE u.school_id = %s
             AND u.is_active = 1
             AND (
                 u.user_type = %s
                 OR EXISTS (
                     SELECT 1
                     FROM user_roles role_assignment
                     WHERE role_assignment.user_id = u.id
                       AND role_assignment.school_id = u.school_id
                       AND role_assignment.user_type = %s
                 )
             )""",
        (message, notification_type, link, school_id, role, role)
    )
