"""Notice Board and Circulars Management for SchoolSync.

Allows Administrators, Principals, and FA Staff to broadcast official
announcements, circulars, urgent alerts, and academic notices, and allows
all roles (Students, Teachers, Staff) to view and filter them.
"""

from flask import Blueprint, request, redirect, url_for, flash, session, jsonify, abort
from utils.mobile_responses import render_template
from database.connection import query
from routes.auth_routes import login_required

notice_bp = Blueprint('notices', __name__, url_prefix='/notices')

STAFF_ROLES = {'IT_Admin', 'Principal', 'Finance', 'FA'}
CATEGORIES = ['General', 'Academic', 'Holiday', 'Event', 'Exam', 'Urgent']
PRIORITIES = ['Normal', 'High', 'Urgent']
TARGET_ROLES = ['All', 'Student', 'Teacher', 'FA', 'Finance', 'Principal', 'IT_Admin']


def _student_notice_scope(user_type, school_id):
    if user_type != 'Student':
        return '', []
    student = query(
        """SELECT s.section_id, sec.grade_id
           FROM students s
           LEFT JOIN sections sec ON sec.id = s.section_id
           LEFT JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
           WHERE s.user_id = %s AND s.school_id = %s
             AND (sec.id IS NULL OR g.id IS NOT NULL)""",
        (session.get('user_id'), school_id),
        fetch_one=True
    )
    if not student:
        return ' AND a.grade_id IS NULL AND a.section_id IS NULL', []
    return (
        ' AND (a.grade_id IS NULL OR a.grade_id = %s)'
        ' AND (a.section_id IS NULL OR a.section_id = %s)',
        [student.get('grade_id'), student.get('section_id')],
    )


@notice_bp.route('/')
@login_required()
def index():
    school_id = session.get('school_id', 1)
    user_type = session.get('user_type')
    is_staff = user_type in STAFF_ROLES

    category = request.args.get('category', '').strip()
    priority = request.args.get('priority', '').strip()
    search = request.args.get('search', '').strip()

    sql = """
        SELECT a.*, u.username as posted_by_name, u.user_type as posted_by_role,
               g.name as grade_name, s.name as section_name
        FROM announcements a
        LEFT JOIN users u ON a.posted_by = u.id
        LEFT JOIN grades g ON a.grade_id = g.id
        LEFT JOIN sections s ON a.section_id = s.id
        WHERE a.school_id = %s
    """
    params = [school_id]

    # Non-staff users only see active notices targeted to their role or 'All'
    if not is_staff:
        sql += " AND a.is_active = 1 AND a.target_role IN ('All', %s)"
        params.append(user_type)
        student_scope_sql, student_scope_params = _student_notice_scope(
            user_type,
            school_id,
        )
        sql += student_scope_sql
        params.extend(student_scope_params)

    if category and category != 'All':
        sql += " AND a.category = %s"
        params.append(category)

    if priority and priority != 'All':
        sql += " AND a.priority = %s"
        params.append(priority)

    if search:
        sql += " AND (a.title LIKE %s OR a.content LIKE %s)"
        params.extend([f"%{search}%", f"%{search}%"])

    sql += " ORDER BY FIELD(a.priority, 'Urgent', 'High', 'Normal'), a.created_at DESC"

    notices = query(sql, tuple(params), fetch=True) or []
    grades = query("SELECT id, name FROM grades WHERE school_id = %s ORDER BY name", (school_id,), fetch=True) or []
    sections = query("SELECT s.id, s.name, s.grade_id FROM sections s JOIN grades g ON s.grade_id = g.id WHERE g.school_id = %s ORDER BY s.name", (school_id,), fetch=True) or []

    urgent_count = sum(1 for n in notices if n.get('priority') == 'Urgent' and n.get('is_active'))

    return render_template(
        'notices/index.html',
        notices=notices,
        categories=CATEGORIES,
        priorities=PRIORITIES,
        target_roles=TARGET_ROLES,
        selected_category=category,
        selected_priority=priority,
        search=search,
        is_staff=is_staff,
        grades=grades,
        sections=sections,
        urgent_count=urgent_count
    )


@notice_bp.route('/create', methods=['POST'])
@login_required(['IT_Admin', 'Principal', 'FA'])
def create():
    title = request.form.get('title', '').strip()
    content = request.form.get('content', '').strip()
    category = request.form.get('category', 'General').strip()
    priority = request.form.get('priority', 'Normal').strip()
    target_role = request.form.get('target_role', 'All').strip()
    grade_id = request.form.get('grade_id') or None
    section_id = request.form.get('section_id') or None

    if not title or not content:
        flash('Title and content are required.', 'danger')
        return redirect(url_for('notices.index'))

    if category not in CATEGORIES:
        category = 'General'
    if priority not in PRIORITIES:
        priority = 'Normal'
    if target_role not in TARGET_ROLES:
        target_role = 'All'

    school_id = session.get('school_id', 1)
    if grade_id and not query(
        "SELECT id FROM grades WHERE id = %s AND school_id = %s",
        (grade_id, school_id),
        fetch_one=True
    ):
        abort(400)
    if section_id and not query(
        """SELECT sec.id FROM sections sec
           JOIN grades g ON g.id = sec.grade_id
           WHERE sec.id = %s AND g.school_id = %s""",
        (section_id, school_id),
        fetch_one=True
    ):
        abort(400)
    query(
        """INSERT INTO announcements
           (school_id, title, content, posted_by, target_role, grade_id, section_id, is_active, priority, category)
           VALUES (%s, %s, %s, %s, %s, %s, %s, 1, %s, %s)""",
        (school_id, title, content, session['user_id'], target_role, grade_id, section_id, priority, category)
    )

    flash('Announcement published to the Notice Board successfully.', 'success')
    return redirect(url_for('notices.index'))


@notice_bp.route('/toggle/<int:notice_id>', methods=['POST'])
@login_required(['IT_Admin', 'Principal', 'FA'])
def toggle(notice_id):
    school_id = session.get('school_id', 1)
    notice = query("SELECT id, is_active FROM announcements WHERE id = %s AND school_id = %s", (notice_id, school_id), fetch_one=True)
    if not notice:
        abort(404)

    new_status = 0 if notice['is_active'] else 1
    query(
        "UPDATE announcements SET is_active = %s WHERE id = %s AND school_id = %s",
        (new_status, notice_id, school_id)
    )
    flash('Notice status updated.', 'info')
    return redirect(url_for('notices.index'))


@notice_bp.route('/delete/<int:notice_id>', methods=['POST'])
@login_required(['IT_Admin', 'Principal', 'FA'])
def delete(notice_id):
    school_id = session.get('school_id', 1)
    notice = query(
        "SELECT id FROM announcements WHERE id = %s AND school_id = %s",
        (notice_id, school_id),
        fetch_one=True
    )
    if not notice:
        abort(404)
    query("DELETE FROM announcements WHERE id = %s AND school_id = %s", (notice_id, school_id))
    flash('Notice deleted successfully.', 'success')
    return redirect(url_for('notices.index'))


@notice_bp.route('/api/latest')
@login_required()
def api_latest():
    user_type = session.get('user_type')
    school_id = session.get('school_id', 1)
    student_scope_sql, student_scope_params = _student_notice_scope(
        user_type,
        school_id,
    )
    notices = query(
        """SELECT id, title, priority, category, created_at
           FROM announcements
           WHERE school_id = %s AND is_active = 1 AND target_role IN ('All', %s)
           """ + student_scope_sql + """
           ORDER BY FIELD(priority, 'Urgent', 'High', 'Normal'), created_at DESC
           LIMIT 5""",
        (school_id, user_type, *student_scope_params),
        fetch=True
    ) or []
    return jsonify(notices)
