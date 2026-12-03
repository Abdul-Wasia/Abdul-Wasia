from flask import Blueprint, request, jsonify, session
from datetime import date, datetime, timedelta, time
import hashlib
import secrets
from database.connection import query, transaction, hash_password, check_password
from routes.auth_routes import (login_required, can_resend_otp, OTP_MAX_ATTEMPTS,
                               login_is_throttled, record_login_failure, clear_login_failures, log_activity)
from security.csrf import get_csrf_token
from utils.email_utils import send_otp_email
from routes.role_access import get_user_roles

api_bp = Blueprint('api', __name__, url_prefix='/api')


@api_bp.route('/auth/session', methods=['GET'])
def auth_session():
    """Anonymous CSRF bootstrap; credentials are never sent before this exchange."""
    return jsonify({'csrf_token': get_csrf_token()})


@api_bp.before_request
def protect_legacy_api():
    if request.method in {'POST', 'PUT', 'PATCH'} and request.is_json and not isinstance(request.get_json(silent=True), dict):
        return jsonify({'error': 'A JSON object is required.'}), 400
    # Old mobile shortcuts must not bypass the browser's workflow validation or
    # expose whole-school records to students/teachers. The native app uses v1.
    public = {'api.auth_session', 'api.auth_login', 'api.auth_logout',
              'api.api_forgot_password', 'api.api_verify_otp', 'api.api_reset_password'}
    if request.endpoint in public:
        return None
    if not session.get('user_id'):
        if request.endpoint == 'api.auth_user_info':
            return None
        return jsonify({'error': 'Session expired. Please sign in.'}), 401
    from routes.mobile_routes import require_mobile_identity
    denied = require_mobile_identity()
    if denied:
        return denied
    retired = {
        'api.api_fees', 'api.api_create_fee_charge', 'api.api_add_fee_payment',
        'api.api_documents', 'api.api_document_create', 'api.api_payroll_run',
        'api.api_create_admission', 'api.api_review_admission',
        'api.api_save_attendance', 'api.api_add_timetable_entry', 'api.api_assign_course',
        'api.api_save_exam_results', 'api.api_create_user', 'api.api_update_user_roles',
        'api.api_toggle_user', 'api.api_reset_user_password',
    }
    if request.endpoint in retired:
        return jsonify({'error': 'This legacy shortcut has been replaced by the shared school workflow API.',
                        'replacement': '/api/mobile/v1/modules'}), 410
    restricted = {
        'api.api_courses', 'api.api_attendance', 'api.api_timetable',
        'api.api_exam_results', 'api.api_exam_schedule', 'api.api_certificates',
        'api.api_report_card', 'api.api_announcements',
    }
    if request.endpoint in restricted and session.get('user_type') not in {'IT_Admin', 'Principal', 'FA'}:
        return jsonify({'error': 'Use your role-scoped mobile module for this record.'}), 403


@api_bp.after_request
def api_response_security(response):
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-CSRFToken'] = get_csrf_token()
    if request.endpoint in {'api.auth_login', 'auth.api_mobile_login'}:
        if response.status_code >= 400 and response.status_code != 429:
            record_login_failure(request.remote_addr)
        elif response.status_code == 200:
            clear_login_failures(request.remote_addr)
    return response


def _rows_to_list(rows):
    """Convert query result (list of dicts or None) to JSON-safe list."""
    if not rows:
        return []
    return [{k: str(v) if isinstance(v, (time, timedelta)) else v for k,v in r.items()} for r in rows]


def _user_belongs_to_school(user_id, school_id, user_type=None):
    params = [user_id, school_id]
    role_filter = ""
    if user_type:
        role_filter = " AND user_type = %s"
        params.append(user_type)
    return bool(query(
        f"SELECT id FROM users WHERE id = %s AND school_id = %s AND is_active = 1{role_filter}",
        tuple(params),
        fetch_one=True
    ))


def _charge_belongs_to_school(charge_id, school_id):
    return bool(query(
        "SELECT id FROM fee_charges WHERE id = %s AND school_id = %s",
        (charge_id, school_id),
        fetch_one=True
    ))


def _course(school, grade, section, subject, teacher_user=None):
    return query('''SELECT sec.id AS section_id, sub.id AS subject_id, t.id AS teacher_id
                    FROM grades g JOIN sections sec ON sec.grade_id=g.id JOIN subjects sub ON sub.grade_id=g.id
                    LEFT JOIN teachers t ON t.user_id=%s AND t.school_id=g.school_id
                    WHERE g.school_id=%s AND g.name=%s AND sec.name=%s AND sub.subject_name=%s''',
                 (teacher_user,school,grade,section,subject),fetch_one=True)


# =============================================================================
# AUTH
# =============================================================================

@api_bp.route('/auth/login', methods=['POST'])
def auth_login():
    if login_is_throttled(request.remote_addr):
        return jsonify({'error': 'Too many failed attempts. Try again in 15 minutes.'}), 429
    data = request.get_json(silent=True) or request.form
    if not isinstance(data, dict) and request.is_json:
        return jsonify({'error': 'A JSON object is required.'}), 400
    if any(not isinstance(data.get(k, ''), str) for k in ('school_code', 'username', 'password')):
        return jsonify({'error': 'Invalid login fields.'}), 400
    school_code = (data.get('school_code') or '').strip().upper()
    username = (data.get('username') or '').strip()
    password = data.get('password') or ''

    if not username or not password:
        return jsonify({'success': False, 'error': 'Username and password are required.'}), 400

    # Super admin
    super_admin = query(
        """SELECT u.*, s.name as school_name, s.code as school_code
           FROM users u
           LEFT JOIN schools s ON u.school_id = s.id
           WHERE u.username = %s AND u.is_super_admin = 1 AND u.is_active = 1""",
        (username,),
        fetch_one=True
    )
    if super_admin and __import__('database.connection', fromlist=['check_password']).check_password(password, super_admin['password']):
        super_school_id = super_admin['school_id'] or 1
        available_roles = get_user_roles(
            super_admin['id'],
            super_school_id,
            default_role=super_admin['user_type'],
            query_fn=query
        ) or [super_admin['user_type']]
        session.clear()
        session.permanent = True
        session['user_id'] = super_admin['id']
        session['username'] = super_admin['username']
        session['user_type'] = super_admin['user_type']
        session['available_roles'] = available_roles
        session['is_super_admin'] = True
        session['platform_mode'] = True
        session['school_id'] = super_school_id
        session['school_code'] = super_admin['school_code'] or 'DEMO'
        session['school_name'] = super_admin['school_name'] or 'SchoolSync Demo'
        session['email'] = super_admin.get('email', '')
        log_activity(super_admin['id'], 'MOBILE_LOGIN', 'Platform mobile session started')
        return jsonify({
            'success': True,
            'user_id': super_admin['id'],
            'username': super_admin['username'],
            'user_type': super_admin['user_type'],
            'school_name': session['school_name'],
            'school_code': session['school_code'],
            'school_id': session['school_id'],
            'email': session['email'],
            'available_roles': available_roles,
            'is_super_admin': True,
        })

    # Standard tenant login
    school = query(
        "SELECT * FROM schools WHERE UPPER(code) = %s AND status = 'Active'",
        (school_code,),
        fetch_one=True
    )
    if not school:
        return jsonify({'success': False, 'error': 'Invalid school code or inactive school.'}), 400

    user = query(
        "SELECT * FROM users WHERE school_id = %s AND username = %s AND is_active = 1",
        (school['id'], username),
        fetch_one=True
    )
    if user and __import__('database.connection', fromlist=['check_password']).check_password(password, user['password']):
        expiry_date = school.get('subscription_expires_on')
        if expiry_date and expiry_date < date.today():
            return jsonify({'success': False, 'error': 'School account subscription has expired.'}), 403

        available_roles = get_user_roles(
            user['id'],
            school['id'],
            default_role=user['user_type'],
            query_fn=query
        )
        if not available_roles:
            return jsonify({'success': False, 'error': 'Unable to load role access for this account.'}), 500
        session.clear()
        session.permanent = True
        session['user_id'] = user['id']
        session['username'] = user['username']
        session['user_type'] = user['user_type'] if user['user_type'] in available_roles else available_roles[0]
        session['available_roles'] = available_roles
        session['is_super_admin'] = bool(user.get('is_super_admin'))
        session['platform_mode'] = False
        session['school_id'] = school['id']
        session['school_code'] = school['code']
        session['school_name'] = school['name']
        session['email'] = user.get('email', '')

        query("UPDATE users SET last_login = NOW() WHERE id = %s", (user['id'],))
        log_activity(user['id'], 'MOBILE_LOGIN', 'School mobile session started')

        return jsonify({
            'success': True,
            'user_id': user['id'],
            'username': user['username'],
            'user_type': session['user_type'],
            'school_name': school['name'],
            'school_code': school['code'],
            'school_id': school['id'],
            'email': user.get('email', ''),
            'available_roles': available_roles,
            'is_super_admin': bool(user.get('is_super_admin')),
        })

    return jsonify({'success': False, 'error': 'Invalid username or password.'}), 401


@api_bp.route('/auth/user_info', methods=['GET'])
def auth_user_info():
    if 'user_id' not in session:
        return jsonify({'is_logged_in': False}), 200
    return jsonify({
        'is_logged_in': True,
        'user_id': session.get('user_id'),
        'username': session.get('username'),
        'user_type': session.get('user_type'),
        'school_id': session.get('school_id'),
        'school_code': session.get('school_code'),
        'school_name': session.get('school_name'),
        'email': session.get('email'),
        'available_roles': session.get('available_roles', []),
        'is_super_admin': session.get('is_super_admin', False),
    })


@api_bp.route('/auth/logout', methods=['POST'])
def auth_logout():
    session.clear()
    return jsonify({'success': True})


# =============================================================================
# SCHOOLS
# =============================================================================

@api_bp.route('/schools', methods=['GET'])
@login_required(['IT_Admin'])
def api_schools():
    if not (session.get('is_super_admin') and session.get('platform_mode')):
        return jsonify({'error': 'Platform access required.'}), 403
    schools = query(
        """SELECT s.*,
                  (SELECT COUNT(*) FROM users u WHERE u.school_id = s.id) AS user_count,
                  (SELECT COUNT(*) FROM students st WHERE st.school_id = s.id) AS student_count,
                  (SELECT COUNT(*) FROM teachers t WHERE t.school_id = s.id) AS teacher_count
           FROM schools s
           ORDER BY s.name""",
        fetch=True
    )
    return jsonify(_rows_to_list(schools))


@api_bp.route('/schools/<int:school_id>', methods=['GET'])
@login_required(['IT_Admin'])
def api_school_detail(school_id):
    if not (session.get('is_super_admin') and session.get('platform_mode')) and school_id != session.get('school_id'):
        return jsonify({'error': 'School not found.'}), 404
    school = query("SELECT * FROM schools WHERE id = %s", (school_id,), fetch_one=True)
    if not school:
        return jsonify({'error': 'School not found.'}), 404
    return jsonify(dict(school))


@api_bp.route('/schools', methods=['POST'])
@login_required(['IT_Admin'])
def api_create_school():
    if not (session.get('is_super_admin') and session.get('platform_mode')):
        return jsonify({'error': 'Platform access required.'}), 403
    data = request.get_json(silent=True) or request.form
    name = (data.get('name') or '').strip()
    code = (data.get('code') or '').strip().upper()
    address = (data.get('address') or '').strip()
    expiry = data.get('subscription_expires_on')

    if not name or not code:
        return jsonify({'error': 'School name and code are required.'}), 400

    try:
        expires_on = date.fromisoformat(expiry) if expiry else None
    except (TypeError, ValueError):
        return jsonify({'error': 'Invalid expiry date.'}), 400

    created = query(
        """INSERT INTO schools (code, name, address, subscription_expires_on, status)
           VALUES (%s, %s, %s, %s, 'Active')""",
        (code, name, address, expires_on)
    )
    if created:
        return jsonify({'success': True, 'message': 'School created.'}), 201
    return jsonify({'error': 'School code may already exist.'}), 400


@api_bp.route('/schools/<int:school_id>/toggle', methods=['POST'])
@login_required(['IT_Admin'])
def api_toggle_school(school_id):
    if not (session.get('is_super_admin') and session.get('platform_mode')):
        return jsonify({'error': 'Platform access required.'}), 403
    school = query("SELECT status FROM schools WHERE id = %s", (school_id,), fetch_one=True)
    if not school:
        return jsonify({'error': 'School not found.'}), 404
    new_status = 'Inactive' if school['status'] == 'Active' else 'Active'
    query("UPDATE schools SET status = %s WHERE id = %s", (new_status, school_id))
    return jsonify({'success': True, 'status': new_status})


# =============================================================================
# USERS / ACCOUNTS
# =============================================================================

@api_bp.route('/users', methods=['GET'])
@login_required(['IT_Admin'])
def api_users():
    school_id = session.get('school_id', 1)
    role = request.args.get('role')
    where = ["u.school_id = %s", "u.is_super_admin = 0", "u.user_type <> 'GR_Office'"]
    params = [school_id]
    if role:
        where.append("u.user_type = %s")
        params.append(role)
    users = query(
        f"""SELECT u.id, u.username, u.user_type, u.email, u.phone, u.is_active, u.created_at,
                   COALESCE(ia.name, gr.name, p.name, fo.name, f.name, t.name, s.name, u.username) AS full_name
            FROM users u
            LEFT JOIN it_admins ia ON u.id = ia.user_id
            LEFT JOIN gr_office gr ON u.id = gr.user_id
            LEFT JOIN principals p ON u.id = p.user_id
            LEFT JOIN finance_office fo ON u.id = fo.user_id
            LEFT JOIN fa f ON u.id = f.user_id
            LEFT JOIN teachers t ON u.id = t.user_id
            LEFT JOIN students s ON u.id = s.user_id AND s.school_id = u.school_id
            WHERE {' AND '.join(where)}
            ORDER BY u.created_at DESC""",
        tuple(params),
        fetch=True
    )
    return jsonify(_rows_to_list(users))


@api_bp.route('/users', methods=['POST'])
@login_required(['IT_Admin'])
def api_create_user():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    username = (data.get('username') or '').strip()
    password = data.get('password') or ''
    user_type = data.get('user_type')
    name = (data.get('name') or '').strip()
    email = (data.get('email') or '').strip() or None
    phone = (data.get('phone') or '').strip() or None

    if not all([username, password, user_type, name]):
        return jsonify({'error': 'All required fields must be filled.'}), 400
    if user_type not in {'IT_Admin', 'Principal', 'Finance', 'FA', 'Teacher', 'Student'}:
        return jsonify({'error': 'Invalid role.'}), 400
    if user_type == 'Student' and data.get('section_id') and not query(
        'SELECT sec.id FROM sections sec JOIN grades g ON g.id=sec.grade_id WHERE sec.id=%s AND g.school_id=%s',
        (data['section_id'], school_id), fetch_one=True
    ):
        return jsonify({'error':'Section not found.'}),404

    if query("SELECT id FROM users WHERE school_id = %s AND username = %s", (school_id, username), fetch_one=True):
        return jsonify({'error': 'Username already exists.'}), 400

    hashed = hash_password(password)
    user_id = query(
        """INSERT INTO users (school_id, username, password, user_type, email, phone)
           VALUES (%s, %s, %s, %s, %s, %s)""",
        (school_id, username, hashed, user_type, email, phone)
    )
    if not user_id:
        return jsonify({'error': 'Failed to create user.'}), 500

    query("INSERT INTO user_roles (user_id, school_id, user_type, assigned_by) VALUES (%s, %s, %s, %s)",
          (user_id, school_id, user_type, session['user_id']))

    # Role-specific profile
    if user_type == 'Teacher':
        query("""INSERT INTO teachers (school_id, user_id, name, subject, qualification, phone, email, hire_date)
                 VALUES (%s, %s, %s, %s, %s, %s, %s, %s)""",
              (school_id, user_id, name, data.get('subject', ''), data.get('qualification', ''), phone, email, data.get('hire_date') or None))
    elif user_type == 'Student':
        section_id = data.get('section_id')
        roll_number = (data.get('roll_number') or '').strip()
        query("""INSERT INTO students (school_id, user_id, student_system_id, name, section_id, roll_number, admission_date, status)
                 VALUES (%s, %s, %s, %s, %s, %s, %s, 'PendingLogin')""",
              (school_id, user_id, f"SS-{date.today().year}-{user_id:04d}", name, section_id, roll_number, date.today().isoformat()))
    elif user_type == 'Principal':
        query("INSERT INTO principals (user_id, name, phone) VALUES (%s, %s, %s)", (user_id, name, phone))
    elif user_type == 'FA':
        query("INSERT INTO fa (user_id, name, phone) VALUES (%s, %s, %s)", (user_id, name, phone))
    elif user_type == 'Finance':
        query("INSERT INTO finance_office (school_id, user_id, name, phone) VALUES (%s, %s, %s, %s)", (school_id, user_id, name, phone))
    elif user_type == 'IT_Admin':
        query("INSERT INTO it_admins (user_id, name, phone, role) VALUES (%s, %s, %s, %s)", (user_id, name, phone, 'School Administrator'))

    return jsonify({'success': True, 'user_id': user_id, 'message': f'{user_type} created.'}), 201


@api_bp.route('/users/<int:user_id>/roles', methods=['POST'])
@login_required(['IT_Admin'])
def api_update_user_roles(user_id):
    school_id = session.get('school_id', 1)
    data = request.get_json(silent=True) or request.form
    selected_roles = set(data.getlist('roles') if hasattr(data, 'getlist') else data.get('roles', []))
    if isinstance(selected_roles, str):
        selected_roles = {selected_roles}

    valid_roles = {'IT_Admin', 'Principal', 'Finance', 'FA', 'Teacher', 'Student'}
    invalid = selected_roles - valid_roles
    if invalid:
        return jsonify({'error': f'Invalid roles: {", ".join(invalid)}'}), 400

    user = query(
        "SELECT id, user_type FROM users WHERE id = %s AND school_id = %s AND is_super_admin = 0 AND user_type <> 'GR_Office'",
        (user_id, school_id), fetch_one=True
    )
    if not user:
        return jsonify({'error': 'User not found.'}), 404

    assigned_rows = query(
        "SELECT user_type FROM user_roles WHERE user_id = %s AND school_id = %s",
        (user_id, school_id), fetch=True
    ) or []
    assigned_roles = {row['user_type'] for row in assigned_rows}
    assigned_roles.add(user['user_type'])  # keep original

    writes = []
    for role in selected_roles - assigned_roles:
        writes.append(("INSERT IGNORE INTO user_roles (user_id, school_id, user_type, assigned_by) VALUES (%s, %s, %s, %s)",
                       (user_id, school_id, role, session['user_id'])))
    for role in assigned_roles - selected_roles:
        if role != user['user_type']:
            writes.append(("DELETE FROM user_roles WHERE user_id = %s AND school_id = %s AND user_type = %s",
                           (user_id, school_id, role)))

    if writes and not transaction(writes):
        return jsonify({'error': 'Could not update roles.'}), 500

    return jsonify({'success': True, 'message': 'Roles updated.'})


@api_bp.route('/users/<int:user_id>/toggle', methods=['POST'])
@login_required(['IT_Admin'])
def api_toggle_user(user_id):
    school_id = session.get('school_id', 1)
    user = query("SELECT is_active FROM users WHERE id = %s AND school_id = %s AND is_super_admin = 0", (user_id, school_id), fetch_one=True)
    if not user:
        return jsonify({'error': 'User not found.'}), 404
    new_status = 0 if user['is_active'] else 1
    query("UPDATE users SET is_active = %s WHERE id = %s AND school_id = %s", (new_status, user_id, school_id))
    return jsonify({'success': True, 'is_active': bool(new_status)})


@api_bp.route('/users/<int:user_id>/reset-password', methods=['POST'])
@login_required(['IT_Admin'])
def api_reset_user_password(user_id):
    school_id = session.get('school_id', 1)
    data = request.get_json(silent=True) or request.form
    new_password = data.get('new_password', '')
    if len(new_password) < 6:
        return jsonify({'error': 'Password must be at least 6 characters.'}), 400
    user = query("SELECT id FROM users WHERE id = %s AND school_id = %s AND is_super_admin = 0", (user_id, school_id), fetch_one=True)
    if not user:
        return jsonify({'error': 'User not found.'}), 404
    query("UPDATE users SET password = %s WHERE id = %s AND school_id = %s", (hash_password(new_password), user_id, school_id))
    return jsonify({'success': True, 'message': 'Password reset.'})


# =============================================================================
# GRADES
# =============================================================================

@api_bp.route('/grades', methods=['GET'])
@login_required()
def api_grades():
    school_id = session.get('school_id', 1)
    grades = query(
        "SELECT g.*, COUNT(s.id) as section_count FROM grades g LEFT JOIN sections s ON g.id = s.grade_id WHERE g.school_id = %s GROUP BY g.id ORDER BY g.name",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(grades))


@api_bp.route('/grades', methods=['POST'])
@login_required(['IT_Admin'])
def api_create_grade():
    data = request.get_json(silent=True) or request.form
    name = (data.get('name') or '').strip()
    school_id = session.get('school_id', 1)
    if not name:
        return jsonify({'error': 'Grade name is required.'}), 400
    query("INSERT INTO grades (school_id, name, created_by) VALUES (%s, %s, %s)", (school_id, name, session['user_id']))
    return jsonify({'success': True, 'message': 'Grade created.'}), 201


# =============================================================================
# SECTIONS
# =============================================================================

@api_bp.route('/sections/<int:grade_id>', methods=['GET'])
@login_required()
def api_sections_by_grade(grade_id):
    school_id = session.get('school_id', 1)
    sections = query(
        """SELECT s.*, g.name as grade_name FROM sections s JOIN grades g ON s.grade_id = g.id
           WHERE s.grade_id = %s AND g.school_id = %s ORDER BY s.name""",
        (grade_id, school_id), fetch=True
    )
    return jsonify(_rows_to_list(sections))


@api_bp.route('/sections', methods=['POST'])
@login_required(['IT_Admin'])
def api_create_section():
    data = request.get_json(silent=True) or request.form
    grade_id = data.get('grade_id')
    name = (data.get('name') or '').strip()
    capacity = data.get('capacity', 40)
    school_id = session.get('school_id', 1)
    if not grade_id or not name:
        return jsonify({'error': 'Grade and section name are required.'}), 400
    if not query('SELECT id FROM grades WHERE id=%s AND school_id=%s', (grade_id, school_id), fetch_one=True):
        return jsonify({'error':'Grade not found.'}), 404
    query("INSERT INTO sections (grade_id, name, capacity) VALUES (%s, %s, %s)", (grade_id, name, capacity))
    return jsonify({'success': True, 'message': 'Section created.'}), 201


# =============================================================================
# SUBJECTS
# =============================================================================

@api_bp.route('/subjects/<int:grade_id>', methods=['GET'])
@login_required()
def api_subjects_by_grade(grade_id):
    school_id = session.get('school_id', 1)
    subjects = query(
        """SELECT s.*, g.name as grade_name FROM subjects s JOIN grades g ON s.grade_id = g.id
           WHERE s.grade_id = %s AND g.school_id = %s ORDER BY s.subject_name""",
        (grade_id, school_id), fetch=True
    )
    return jsonify(_rows_to_list(subjects))


@api_bp.route('/subjects', methods=['POST'])
@login_required(['IT_Admin'])
def api_create_subject():
    data = request.get_json(silent=True) or request.form
    subject_name = (data.get('subject_name') or '').strip()
    grade_id = data.get('grade_id')
    subject_type = data.get('type', 'Theory')
    description = data.get('description', '')
    school_id = session.get('school_id', 1)
    if not subject_name or not grade_id:
        return jsonify({'error': 'Subject name and grade are required.'}), 400
    if not query('SELECT id FROM grades WHERE id=%s AND school_id=%s', (grade_id, school_id), fetch_one=True):
        return jsonify({'error':'Grade not found.'}), 404
    query("INSERT INTO subjects (subject_name, grade_id, type, description) VALUES (%s, %s, %s, %s)",
          (subject_name, grade_id, subject_type, description))
    return jsonify({'success': True, 'message': 'Subject created.'}), 201


# =============================================================================
# COURSE ASSIGNMENTS
# =============================================================================

@api_bp.route('/courses', methods=['GET'])
@login_required()
def api_courses():
    school_id = session.get('school_id', 1)
    courses = query(
        """SELECT c.id,g.name AS grade,sec.name AS section,sub.subject_name AS subject,t.name AS teacher_name,
                  u.username AS teacher_username,u.id AS teacher_user_id,l.periods_per_week AS weekly_periods
           FROM subject_teachers c JOIN sections sec ON sec.id=c.section_id JOIN grades g ON g.id=sec.grade_id
           JOIN subjects sub ON sub.id=c.subject_id AND sub.grade_id=g.id JOIN teachers t ON t.id=c.teacher_id AND t.school_id=g.school_id
           JOIN users u ON u.id=t.user_id LEFT JOIN timetable_course_loads l ON l.assignment_id=c.id
           WHERE g.school_id=%s ORDER BY grade,section,subject""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(courses))


@api_bp.route('/courses/assign', methods=['POST'])
@login_required(['FA', 'Principal', 'IT_Admin'])
def api_assign_course():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    grade = (data.get('grade') or '').strip()
    section = (data.get('section') or '').strip()
    subject = (data.get('subject') or '').strip()
    teacher_id = data.get('teacher_id')
    weekly_periods = data.get('weekly_periods', 1)

    if not all([grade, section, subject, teacher_id]):
        return jsonify({'error': 'Grade, section, subject, and teacher are required.'}), 400
    if not _user_belongs_to_school(teacher_id, school_id, 'Teacher'):
        return jsonify({'error': 'The selected teacher does not belong to this school.'}), 400

    c = _course(school_id,grade,section,subject,teacher_id)
    if not c or not c['teacher_id']:
        return jsonify({'error':'Course not found.'}),404
    keys = (c['teacher_id'],c['subject_id'],c['section_id'])
    if not transaction([('''INSERT INTO subject_teachers (teacher_id,subject_id,section_id,assigned_by) VALUES (%s,%s,%s,%s)
                            ON DUPLICATE KEY UPDATE assigned_by=VALUES(assigned_by)''', (*keys,session['user_id'])),
                        ('''INSERT INTO timetable_course_loads (assignment_id,periods_per_week) SELECT id,%s FROM subject_teachers
                            WHERE teacher_id=%s AND subject_id=%s AND section_id=%s ON DUPLICATE KEY UPDATE periods_per_week=VALUES(periods_per_week)''', (weekly_periods,*keys))]):
        return jsonify({'error':'Course assignment failed.'}),400
    return jsonify({'success': True, 'message': 'Course assigned.'})


# =============================================================================
# ATTENDANCE
# =============================================================================

@api_bp.route('/attendance', methods=['GET'])
@login_required()
def api_attendance():
    school_id = session.get('school_id', 1)
    section_id = request.args.get('section_id')
    attendance_date = request.args.get('date', date.today().isoformat())
    where = ["s.school_id = %s", "a.date = %s"]
    params = [school_id, attendance_date]
    if section_id:
        where.append("a.section_id = %s")
        params.append(section_id)
    records = query(
        f"""SELECT a.*,a.date AS attendance_date,s.user_id AS student_user_id, s.name AS student_name, s.roll_number
            FROM attendance a JOIN students s ON s.id=a.student_id
            WHERE {' AND '.join(where)}
            ORDER BY s.name""",
        tuple(params), fetch=True
    )
    return jsonify(_rows_to_list(records))


@api_bp.route('/attendance/save', methods=['POST'])
@login_required(['Teacher', 'FA', 'Principal', 'IT_Admin'])
def api_save_attendance():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    student_user_id = data.get('student_user_id')
    grade = (data.get('grade') or '').strip()
    section = (data.get('section') or '').strip()
    attendance_date = data.get('attendance_date', date.today().isoformat())
    subject = (data.get('subject') or '').strip()
    status = data.get('status')
    marked_by = session['user_id']

    if not all([student_user_id, grade, section, status]):
        return jsonify({'error': 'Student, grade, section, and status are required.'}), 400
    if status not in {'Present', 'Absent', 'Late', 'Leave'}:
        return jsonify({'error': 'Invalid status.'}), 400
    if not _user_belongs_to_school(student_user_id, school_id, 'Student'):
        return jsonify({'error': 'The selected student does not belong to this school.'}), 400
    if not _user_belongs_to_school(marked_by, school_id):
        return jsonify({'error': 'The selected marker does not belong to this school.'}), 400

    c = _course(school_id,grade,section,subject,marked_by)
    if not c:
        return jsonify({'error':'Course not found.'}),404
    saved = query('''INSERT INTO attendance (student_id,section_id,subject_id,teacher_id,date,status)
                     SELECT s.id,s.section_id,st.subject_id,st.teacher_id,%s,%s FROM students s
                     JOIN subject_teachers st ON st.section_id=s.section_id JOIN teachers t ON t.id=st.teacher_id AND t.school_id=s.school_id
                     WHERE s.school_id=%s AND s.user_id=%s AND s.section_id=%s AND st.subject_id=%s
                       AND (%s IS NULL OR st.teacher_id=%s) ORDER BY st.id LIMIT 1
                     ON DUPLICATE KEY UPDATE status=VALUES(status)''',
                  (attendance_date,status,school_id,student_user_id,c['section_id'],c['subject_id'],c['teacher_id'],c['teacher_id']))
    if not saved and not query('SELECT id FROM attendance WHERE section_id=%s AND subject_id=%s AND date=%s AND student_id IN (SELECT id FROM students WHERE school_id=%s AND user_id=%s)',(c['section_id'],c['subject_id'],attendance_date,school_id,student_user_id),fetch_one=True):
        return jsonify({'error':'Student or course assignment not found.'}),404
    return jsonify({'success': True, 'message': 'Attendance saved.'})


# =============================================================================
# TIMETABLE
# =============================================================================

@api_bp.route('/timetable', methods=['GET'])
@login_required()
def api_timetable():
    school_id = session.get('school_id', 1)
    entries = query(
        """SELECT t.*,teacher.name AS teacher_name,teacher.user_id AS teacher_user_id,g.name AS grade,sec.name AS section,sub.subject_name AS subject
           FROM timetable t JOIN sections sec ON sec.id=t.section_id JOIN grades g ON g.id=sec.grade_id
           JOIN teachers teacher ON teacher.id=t.teacher_id AND teacher.school_id=g.school_id JOIN subjects sub ON sub.id=t.subject_id
           WHERE g.school_id = %s
           ORDER BY CASE t.day WHEN 'Monday' THEN 1 WHEN 'Tuesday' THEN 2 WHEN 'Wednesday' THEN 3
             WHEN 'Thursday' THEN 4 WHEN 'Friday' THEN 5 WHEN 'Saturday' THEN 6 ELSE 7 END, t.period""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(entries))


@api_bp.route('/timetable/settings', methods=['GET'])
@login_required()
def api_timetable_settings():
    school_id = session.get('school_id', 1)
    periods = query('SELECT * FROM school_timetable_periods WHERE school_id=%s ORDER BY period',(school_id,),fetch=True)
    return jsonify({'periods':_rows_to_list(periods)})


@api_bp.route('/timetable/entries', methods=['POST'])
@login_required(['FA', 'Principal', 'IT_Admin'])
def api_add_timetable_entry():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    grade = (data.get('grade') or '').strip()
    section = (data.get('section') or '').strip()
    day = data.get('day')
    period = data.get('period')
    subject = (data.get('subject') or '').strip()
    teacher_id = data.get('teacher_id')
    room = (data.get('room') or '').strip()

    if not all([grade, section, day, period, subject, teacher_id]):
        return jsonify({'error': 'All timetable fields are required.'}), 400
    if not _user_belongs_to_school(teacher_id, school_id, 'Teacher'):
        return jsonify({'error': 'The selected teacher does not belong to this school.'}), 400

    c = _course(school_id,grade,section,subject,teacher_id)
    if not c or not c['teacher_id']:
        return jsonify({'error':'Course not found.'}),404
    saved = query('''INSERT INTO timetable (section_id,subject_id,teacher_id,day,period,start_time,end_time,room_type)
                     SELECT %s,%s,%s,%s,period,start_time,end_time,%s FROM school_timetable_periods WHERE school_id=%s AND period=%s''',
                  (c['section_id'],c['subject_id'],c['teacher_id'],day,room or 'Classroom',school_id,period))
    if not saved:
        return jsonify({'error':'Period not configured.'}),400
    return jsonify({'success': True, 'message': 'Timetable entry added.'}), 201


# =============================================================================
# EXAM RESULTS
# =============================================================================

@api_bp.route('/exam-results', methods=['GET'])
@login_required()
def api_exam_results():
    school_id = session.get('school_id', 1)
    results = query(
        """SELECT r.*,u.username AS student_username,s.name AS student_name,s.user_id AS student_user_id,
                  sub.subject_name AS subject,r.marks_obtained*100 AS marks_hundredths,r.total_marks*100 AS total_hundredths
           FROM results r JOIN students s ON s.id=r.student_id JOIN users u ON u.id=s.user_id
           JOIN subjects sub ON sub.id=r.subject_id WHERE s.school_id=%s ORDER BY r.exam_date DESC,subject""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(results))


@api_bp.route('/exam-results/save', methods=['POST'])
@login_required(['Teacher'])
def api_save_exam_results():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    grade = (data.get('grade') or '').strip()
    section = (data.get('section') or '').strip()
    subject = (data.get('subject') or '').strip()
    exam_type = data.get('exam_type')
    exam_date = data.get('exam_date')
    total_hundredths = data.get('total_hundredths')
    marks_json = data.get('marks')

    if not all([grade, section, subject, exam_type, exam_date, total_hundredths, marks_json]):
        return jsonify({'error': 'All result fields are required.'}), 400

    try:
        marks_by_student = __import__('json').loads(marks_json) if isinstance(marks_json, str) else marks_json
    except Exception:
        return jsonify({'error': 'Invalid marks format.'}), 400

    writes = []
    for student_id, marks in marks_by_student.items():
        if not _user_belongs_to_school(student_id, school_id, 'Student'):
            return jsonify({'error': 'A selected student does not belong to this school.'}), 400
        c = _course(school_id,grade,section,subject,session['user_id'])
        stu = c and query('''SELECT s.id FROM students s JOIN subject_teachers st ON st.section_id=s.section_id
                              WHERE s.user_id=%s AND s.school_id=%s AND s.section_id=%s AND st.subject_id=%s AND st.teacher_id=%s''',
                          (student_id,school_id,c['section_id'],c['subject_id'],c['teacher_id']),fetch_one=True)
        if not stu:
            return jsonify({'error':'Student outside assigned course.'}),403
        keys = (stu['id'],c['subject_id'],exam_type,exam_date)
        existing = query('SELECT id FROM results WHERE student_id=%s AND subject_id=%s AND exam_type=%s AND exam_date=%s ORDER BY id LIMIT 1',keys,fetch_one=True)
        values = (int(marks)/100,int(total_hundredths)/100)
        if existing:
            writes.append(('UPDATE results SET marks_obtained=%s,total_marks=%s WHERE id=%s',(*values,existing['id'])))
        else:
            writes.append(('INSERT INTO results (student_id,subject_id,exam_type,exam_date,marks_obtained,total_marks) VALUES (%s,%s,%s,%s,%s,%s)',(*keys,*values)))

    if not transaction(writes):
        return jsonify({'error': 'Failed to save results.'}), 500
    return jsonify({'success': True, 'message': 'Results saved.'})


# =============================================================================
# EXAM SCHEDULE
# =============================================================================

@api_bp.route('/exam-schedule', methods=['GET'])
@login_required()
def api_exam_schedule():
    school_id = session.get('school_id', 1)
    schedule = query(
        """SELECT e.*, g.name AS grade, sub.subject_name AS subject FROM exam_schedule e
           JOIN grades g ON g.id=e.grade_id JOIN subjects sub ON sub.id=e.subject_id AND sub.grade_id=g.id
           WHERE g.school_id=%s ORDER BY exam_date,start_time""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(schedule))


@api_bp.route('/exam-schedule', methods=['POST'])
@login_required(['FA', 'Principal', 'IT_Admin'])
def api_create_exam_schedule():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    grade = (data.get('grade') or '').strip()
    subject = (data.get('subject') or '').strip()
    exam_type = data.get('exam_type')
    exam_date = data.get('exam_date')
    start_minute = data.get('start_minute')
    end_minute = data.get('end_minute')
    room = (data.get('room') or '').strip()

    if not all([grade, subject, exam_type, exam_date]):
        return jsonify({'error': 'Grade, subject, exam type, and date are required.'}), 400

    try:
        start,end = [time(*divmod(int(v),60)) if v not in ('',None) else None for v in (start_minute,end_minute)]
    except (ValueError,TypeError):
        return jsonify({'error':'Invalid exam time.'}),400
    saved = query("""INSERT INTO exam_schedule (grade_id,subject_id,exam_type,exam_date,start_time,end_time,room,created_by)
                     SELECT g.id,s.id,%s,%s,%s,%s,%s,%s FROM grades g JOIN subjects s ON s.grade_id=g.id
                     WHERE g.school_id=%s AND g.name=%s AND s.subject_name=%s""",
                  (exam_type,exam_date,start,end,room,session['user_id'],school_id,grade,subject))
    if not saved:
        return jsonify({'error':'Grade or subject not found.'}),404
    return jsonify({'success': True, 'message': 'Exam scheduled.'}), 201


# =============================================================================
# FEES
# =============================================================================

@api_bp.route('/fees', methods=['GET'])
@login_required()
def api_fees():
    school_id = session.get('school_id', 1)
    fees = query(
        """SELECT c.*, u.username AS student_name,
                  COALESCE((SELECT SUM(p.amount_minor) FROM fee_payments p WHERE p.charge_id = c.id AND p.school_id = c.school_id), 0) AS paid_minor
           FROM fee_charges c
           JOIN users u ON u.id = c.student_user_id
           WHERE c.school_id = %s
           ORDER BY c.due_date, c.id""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(fees))


@api_bp.route('/fees/charge', methods=['POST'])
@login_required(['Finance', 'IT_Admin', 'Principal'])
def api_create_fee_charge():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    student_user_id = data.get('student_user_id')
    title = (data.get('title') or '').strip()
    amount_minor = data.get('amount_minor')
    due_date = data.get('due_date')
    description = (data.get('description') or '').strip()

    if not all([student_user_id, title, amount_minor, due_date]):
        return jsonify({'error': 'Student, title, amount, and due date are required.'}), 400
    if not _user_belongs_to_school(student_user_id, school_id, 'Student'):
        return jsonify({'error': 'The selected student does not belong to this school.'}), 400

    charge_id = query(
        """INSERT INTO fee_charges (school_id, student_user_id, title, description, amount_minor, due_date, created_by)
           VALUES (%s, %s, %s, %s, %s, %s, %s)""",
        (school_id, int(student_user_id), title, description, int(amount_minor), due_date, session['user_id'])
    )
    return jsonify({'success': True, 'charge_id': charge_id, 'message': 'Fee charge created.'}), 201


@api_bp.route('/fees/payment', methods=['POST'])
@login_required(['Finance', 'IT_Admin', 'Principal'])
def api_add_fee_payment():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    charge_id = data.get('charge_id')
    amount_minor = data.get('amount_minor')
    payment_date = data.get('payment_date')
    method = data.get('method', 'Cash')
    reference = (data.get('reference') or '').strip()

    if not all([charge_id, amount_minor, payment_date]):
        return jsonify({'error': 'Charge, amount, and payment date are required.'}), 400
    if not _charge_belongs_to_school(charge_id, school_id):
        return jsonify({'error': 'The selected fee charge does not belong to this school.'}), 400

    query(
        """INSERT INTO fee_payments (school_id, charge_id, amount_minor, payment_date, method, reference, received_by)
           VALUES (%s, %s, %s, %s, %s, %s, %s)""",
        (school_id, int(charge_id), int(amount_minor), payment_date, method, reference, session['user_id'])
    )
    return jsonify({'success': True, 'message': 'Payment recorded.'})


# =============================================================================
# NOTIFICATIONS
# =============================================================================

@api_bp.route('/notifications', methods=['GET'])
@login_required()
def api_notifications():
    if 'user_id' not in session:
        return jsonify([])
    notifications = query(
        "SELECT * FROM notifications WHERE user_id = %s ORDER BY created_at DESC LIMIT 20",
        (session['user_id'],), fetch=True
    )
    return jsonify(_rows_to_list(notifications))


@api_bp.route('/notifications/read/<int:notif_id>', methods=['POST'])
@login_required()
def api_mark_notification_read(notif_id):
    query("UPDATE notifications SET is_read = 1 WHERE id = %s AND user_id = %s", (notif_id, session['user_id']))
    return jsonify({'success': True})


# =============================================================================
# ADMISSIONS
# =============================================================================

@api_bp.route('/admissions', methods=['GET'])
@login_required(['IT_Admin', 'GR_Office', 'Principal'])
def api_admissions():
    school_id = session.get('school_id', 1)
    status = request.args.get('status')
    where = ["a.school_id = %s"]
    params = [school_id]
    if status:
        where.append("a.status = %s")
        params.append(status)
    admissions = query(
        f"""SELECT a.*, u.username AS student_username
            FROM admission_applications a
            LEFT JOIN students s ON s.id=a.student_id AND s.school_id=a.school_id
            LEFT JOIN users u ON u.id=s.user_id AND u.school_id=a.school_id
            WHERE {' AND '.join(where)}
            ORDER BY a.id DESC""",
        tuple(params), fetch=True
    )
    return jsonify(_rows_to_list(admissions))


@api_bp.route('/admissions', methods=['POST'])
@login_required(['IT_Admin', 'GR_Office', 'Principal'])
def api_create_admission():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    applicant_name = (data.get('applicant_name') or '').strip()
    guardian_name = (data.get('guardian_name') or '').strip()
    applied_grade = (data.get('applied_grade') or '').strip()
    applied_section = (data.get('applied_section') or '').strip()
    guardian_phone = (data.get('guardian_phone') or '').strip()
    date_of_birth = (data.get('date_of_birth') or '').strip()
    gender = (data.get('gender') or '').strip()
    address = (data.get('address') or '').strip()

    if not all([applicant_name, guardian_name, applied_grade, applied_section]):
        return jsonify({'error': 'Student name, guardian, grade, and section are required.'}), 400

    grade = query('SELECT id FROM grades WHERE name=%s AND school_id=%s',(applied_grade,school_id),fetch_one=True)
    if not grade or not date_of_birth or gender not in {'Male','Female','Other'}:
        return jsonify({'error':'A valid grade, date of birth and gender are required.'}),400
    app_id = query(
        """INSERT INTO admission_applications (school_id, application_ref, applicant_name, guardian_name, guardian_phone,
                   applied_grade_id, dob, gender, address, contact_phone, previous_school, previous_grade, token_expires_at,status)
           VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,'Pending Review')""",
        (school_id, secrets.token_hex(12), applicant_name, guardian_name, guardian_phone,
         grade['id'],date_of_birth,gender,address,guardian_phone,data.get('previous_school',''),data.get('previous_grade',''),datetime.now())
    )
    return jsonify({'success': True, 'application_id': app_id, 'message': 'Application submitted.'}), 201


@api_bp.route('/admissions/<int:application_id>/review', methods=['POST'])
@login_required(['IT_Admin', 'GR_Office', 'Principal'])
def api_review_admission(application_id):
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    status = data.get('status')
    note = (data.get('note') or '').strip()
    if status not in {'Approved', 'Rejected', 'Corrections Requested'}:
        return jsonify({'error': 'Invalid status.'}), 400
    query(
        """UPDATE admission_applications SET status = %s, internal_note = %s
           WHERE id = %s AND school_id = %s AND student_id IS NULL
             AND status IN ('Pending Review', 'Corrections Requested')""",
        (status, note, application_id, school_id)
    )
    return jsonify({'success': True, 'message': f'Admission {status.lower()}.', })


# =============================================================================
# PAYROLL
# =============================================================================

@api_bp.route('/payroll', methods=['GET'])
@login_required(['Finance', 'IT_Admin', 'Principal'])
def api_payroll():
    school_id = session.get('school_id', 1)
    payroll = query(
        """SELECT p.*, t.name AS teacher_name,t.user_id AS teacher_user_id,r.month_year AS month,p.net_salary*100 AS amount_minor
           FROM payroll_items p JOIN payroll_runs r ON r.id=p.payroll_run_id JOIN teachers t ON t.id=p.teacher_id AND t.school_id=r.school_id
           WHERE r.school_id = %s ORDER BY r.month_year DESC,t.name""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(payroll))


@api_bp.route('/payroll/run', methods=['POST'])
@login_required(['Finance', 'IT_Admin', 'Principal'])
def api_payroll_run():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    month = data.get('month')
    teacher_id = data.get('teacher_id')
    amount_minor = data.get('amount_minor')
    if not month or not teacher_id or not amount_minor:
        return jsonify({'error': 'Month, teacher, and amount are required.'}), 400
    if not _user_belongs_to_school(teacher_id, school_id, 'Teacher'):
        return jsonify({'error': 'The selected teacher does not belong to this school.'}), 400
    if not transaction([('INSERT IGNORE INTO payroll_runs (school_id,month_year,created_by) VALUES (%s,%s,%s)',(school_id,month,session['user_id'])),
                        ('''INSERT INTO payroll_items (payroll_run_id,teacher_id,employment_type,monthly_salary,annual_leave_days,deduction_basis,net_salary)
                            SELECT r.id,t.id,COALESCE(p.employment_type,'Permanent'),%s,COALESCE(p.annual_leave_days,20),COALESCE(p.deduction_basis,'PerDay'),%s
                            FROM payroll_runs r JOIN teachers t ON t.school_id=r.school_id LEFT JOIN teacher_payroll_profiles p ON p.teacher_id=t.id
                            WHERE r.school_id=%s AND r.month_year=%s AND t.user_id=%s''',(int(amount_minor)/100,int(amount_minor)/100,school_id,month,teacher_id))]):
        return jsonify({'error':'Could not create payroll item.'}),400
    return jsonify({'success': True, 'message': 'Payroll item created.'}), 201


# =============================================================================
# LIBRARY
# =============================================================================

@api_bp.route('/library', methods=['GET'])
@login_required()
def api_library():
    school_id = session.get('school_id', 1)
    books = query(
        "SELECT * FROM library_books WHERE school_id = %s ORDER BY title",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(books))


@api_bp.route('/library', methods=['POST'])
@login_required(['IT_Admin', 'Principal', 'FA'])
def api_library_add():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    title = (data.get('title') or '').strip()
    author = (data.get('author') or '').strip()
    isbn = (data.get('isbn') or '').strip()
    if not title:
        return jsonify({'error': 'Book title is required.'}), 400
    query(
        """INSERT INTO library_books (school_id, title, author, isbn, available_copies)
           VALUES (%s, %s, %s, %s, 1)""",
        (school_id, title, author, isbn)
    )
    return jsonify({'success': True, 'message': 'Book added.'}), 201


# =============================================================================
# ANNOUNCEMENTS
# =============================================================================

@api_bp.route('/announcements', methods=['GET'])
@login_required()
def api_announcements():
    school_id = session.get('school_id', 1)
    announcements = query(
        """SELECT a.*, u.username AS created_by_name
           FROM announcements a
           JOIN users u ON u.id = a.posted_by AND u.school_id=a.school_id
           WHERE a.school_id = %s AND a.is_active = 1
           ORDER BY a.created_at DESC""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(announcements))


@api_bp.route('/announcements', methods=['POST'])
@login_required(['IT_Admin', 'Principal', 'FA'])
def api_announcement_create():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    title = (data.get('title') or '').strip()
    content = (data.get('content') or '').strip()
    if not title or not content:
        return jsonify({'error': 'Title and content are required.'}), 400
    query(
        """INSERT INTO announcements (school_id, title, content, posted_by, is_active)
           VALUES (%s, %s, %s, %s, 1)""",
        (school_id, title, content, session['user_id'])
    )
    return jsonify({'success': True, 'message': 'Announcement created.'}), 201


# =============================================================================
# DOCUMENTS
# =============================================================================

@api_bp.route('/documents', methods=['GET'])
@login_required()
def api_documents():
    school_id = session.get('school_id', 1)
    documents = query(
        """SELECT d.*, u.username AS uploaded_by_name
           FROM school_documents d
           JOIN users u ON u.id = d.uploaded_by
           WHERE d.school_id = %s
           ORDER BY d.created_at DESC""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(documents))


@api_bp.route('/documents', methods=['POST'])
@login_required(['Teacher', 'IT_Admin', 'Principal', 'FA'])
def api_document_create():
    data = request.get_json(silent=True) or request.form
    school_id = session.get('school_id', 1)
    title = (data.get('title') or '').strip()
    grade = (data.get('grade') or '').strip()
    section = (data.get('section') or '').strip()
    subject = (data.get('subject') or '').strip()
    description = (data.get('description') or '').strip()
    file_name = (data.get('file_name') or '').strip()
    file_extension = (data.get('file_extension') or '').strip()
    file_path = (data.get('file_path') or '').strip()

    if not title or not file_name or not file_path:
        return jsonify({'error': 'Title, file name, and file path are required.'}), 400

    query(
        """INSERT INTO school_documents (school_id, grade, section, subject, title, description,
                   file_name, file_extension, file_path, uploaded_by)
           VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)""",
        (school_id, grade, section, subject, title, description,
         file_name, file_extension, file_path, session['user_id'])
    )
    return jsonify({'success': True, 'message': 'Document uploaded.'}), 201


# =============================================================================
# CERTIFICATES
# =============================================================================

@api_bp.route('/certificates', methods=['GET'])
@login_required()
def api_certificates():
    school_id = session.get('school_id', 1)
    certificates = query(
        """SELECT c.*, s.name AS student_name
           FROM student_certificates c
           JOIN students s ON s.id = c.student_id
           WHERE s.school_id = %s
           ORDER BY c.issued_date DESC""",
        (school_id,), fetch=True
    )
    return jsonify(_rows_to_list(certificates))


# =============================================================================
# REPORT CARDS
# =============================================================================

@api_bp.route('/report-cards/<int:student_id>', methods=['GET'])
@login_required()
def api_report_card(student_id):
    school_id = session.get('school_id', 1)
    student = query(
        "SELECT s.name AS full_name, s.roll_number, g.name AS grade_name, sec.name AS section_name"
        " FROM students s JOIN users u ON u.id = s.user_id"
        " LEFT JOIN sections sec ON sec.id = s.section_id"
        " LEFT JOIN grades g ON g.id = sec.grade_id"
        " WHERE s.id = %s AND s.school_id = %s",
        (student_id, school_id), fetch_one=True
    )
    if not student:
        return jsonify({'error': 'Student not found.'}), 404

    results = query(
        """SELECT sub.subject_name, r.exam_type, r.marks_obtained, r.total_marks, r.grade, r.exam_date
           FROM results r
           JOIN subjects sub ON sub.id = r.subject_id
           WHERE r.student_id = %s
           ORDER BY r.exam_date DESC""",
        (student_id,), fetch=True
    )
    return jsonify({
        'student': dict(student) if student else {},
        'results': _rows_to_list(results),
    })


# =============================================================================
# FORGOT PASSWORD / OTP / CHANGE PASSWORD / PROFILE / ROLE SWITCH
# =============================================================================

def _generate_otp(length=6):
    return ''.join(secrets.choice('0123456789') for _ in range(length))


def _hash_otp(code):
    return hashlib.sha256(str(code).strip().encode('utf-8')).hexdigest()


@api_bp.route('/auth/forgot-password', methods=['POST'])
def api_forgot_password():
    session.pop('otp_verified', None)
    session.pop('otp_verified_at', None)
    if not can_resend_otp():
        return jsonify({'error': 'Please wait before requesting another code.'}), 429
    data = request.get_json(silent=True) or request.form
    school_code = (data.get('school_code') or 'DEMO').strip().upper()
    email = (data.get('email') or '').strip()

    school = query(
        "SELECT id FROM schools WHERE UPPER(code) = %s AND status = 'Active'",
        (school_code,),
        fetch_one=True
    )
    if not school:
        return jsonify({'error': 'School not found.'}), 404

    user = query(
        """SELECT id, username FROM users
           WHERE school_id = %s AND email = %s AND is_active = 1""",
        (school['id'], email),
        fetch_one=True
    )
    if not user:
        return jsonify({'error': 'No active account found with this email.'}), 404

    otp = _generate_otp()
    expires_at = datetime.now() + timedelta(minutes=10)
    otp_hash = _hash_otp(otp)

    query(
        """UPDATE otp_codes SET is_used = 1
           WHERE school_id = %s AND email = %s AND is_used = 0""",
        (school['id'], email)
    )
    query(
        """INSERT INTO otp_codes (school_id, email, code, expires_at)
           VALUES (%s, %s, %s, %s)""",
        (school['id'], email, otp_hash, expires_at)
    )

    session['reset_email'] = email
    session['reset_school_id'] = school['id']
    session['reset_user_id'] = user['id']
    session['otp_attempts'] = 0
    session['otp_last_sent_at'] = datetime.now().isoformat()
    if not send_otp_email(email, otp):
        return jsonify({'error': 'Email delivery unavailable. Please try again later.'}), 503

    return jsonify({
        'success': True,
        'message': 'Check your email for the verification code.',
    })


@api_bp.route('/auth/verify-otp', methods=['POST'])
def api_verify_otp():
    if session.get('otp_attempts', 0) >= OTP_MAX_ATTEMPTS:
        return jsonify({'error': 'Request a new verification code.'}), 429
    if 'reset_email' not in session or 'reset_school_id' not in session:
        return jsonify({'error': 'Please request a password reset first.'}), 400

    data = request.get_json(silent=True) or request.form
    code = (data.get('otp') or '').strip()

    otp_record = query(
        """SELECT * FROM otp_codes
           WHERE school_id = %s AND email = %s
             AND is_used = 0 AND expires_at > NOW()
           ORDER BY created_at DESC LIMIT 1""",
        (session['reset_school_id'], session['reset_email']),
        fetch_one=True
    )

    if not otp_record:
        return jsonify({'error': 'Invalid or expired OTP.'}), 400

    stored_code = otp_record.get('code')
    if stored_code == _hash_otp(code) or stored_code == code:
        query(
            "UPDATE otp_codes SET is_used = 1 WHERE id = %s",
            (otp_record['id'],)
        )
        session['otp_verified'] = True
        session['otp_verified_at'] = datetime.now().isoformat()
        session['otp_attempts'] = 0
        return jsonify({'success': True, 'message': 'OTP verified.'})

    attempts = session.get('otp_attempts', 0) + 1
    session['otp_attempts'] = attempts
    if attempts >= 5:
        session['otp_verified'] = False
        return jsonify({'error': 'Too many invalid OTP attempts.'}), 400

    return jsonify({'error': 'Invalid or expired OTP.'}), 400


@api_bp.route('/auth/reset-password', methods=['POST'])
def api_reset_password():
    if (
        not session.get('otp_verified')
        or 'reset_email' not in session
        or 'reset_school_id' not in session
        or 'reset_user_id' not in session
    ):
        return jsonify({'error': 'Please verify OTP first.'}), 400

    try:
        verified_at = datetime.fromisoformat(session.get('otp_verified_at', ''))
        if datetime.now() - verified_at > timedelta(minutes=10):
            raise ValueError()
    except (ValueError, TypeError):
        session.pop('otp_verified', None)
        return jsonify({'error': 'Password reset verification expired. Request a new code.'}), 400

    data = request.get_json(silent=True) or request.form
    password = data.get('password', '')
    confirm = data.get('confirm_password', '')

    if len(password) < 6:
        return jsonify({'error': 'Password must be at least 6 characters.'}), 400
    if password != confirm:
        return jsonify({'error': 'Passwords do not match.'}), 400

    query(
        "UPDATE users SET password = %s WHERE id = %s AND email = %s AND school_id = %s AND is_active = 1",
        (hash_password(password), session['reset_user_id'], session['reset_email'], session['reset_school_id'])
    )
    session.pop('otp_verified', None)
    session.pop('reset_email', None)
    session.pop('reset_school_id', None)
    session.pop('reset_user_id', None)
    session.pop('otp_verified_at', None)

    return jsonify({'success': True, 'message': 'Password reset successful.'})


@api_bp.route('/auth/change-password', methods=['POST'])
@login_required()
def api_change_password():
    data = request.get_json(silent=True) or request.form
    current_password = data.get('current_password', '')
    new_password = data.get('new_password', '')
    confirm_password = data.get('confirm_password', '')

    user = query(
        "SELECT password FROM users WHERE id = %s AND school_id = %s",
        (session['user_id'], session.get('school_id', 1)),
        fetch_one=True
    )

    if not user or not check_password(current_password, user['password']):
        return jsonify({'error': 'Current password is incorrect.'}), 400
    if len(new_password) < 6:
        return jsonify({'error': 'New password must be at least 6 characters.'}), 400
    if new_password != confirm_password:
        return jsonify({'error': 'New passwords do not match.'}), 400

    query(
        "UPDATE users SET password = %s WHERE id = %s AND school_id = %s",
        (hash_password(new_password), session['user_id'], session.get('school_id', 1))
    )
    return jsonify({'success': True, 'message': 'Password changed successfully.'})


@api_bp.route('/auth/profile', methods=['GET'])
@login_required()
def api_profile():
    user = query(
        """SELECT id, username, user_type, email, is_active, created_at, last_login
           FROM users WHERE id = %s AND school_id = %s""",
        (session['user_id'], session.get('school_id', 1)),
        fetch_one=True
    )
    if not user:
        return jsonify({'error': 'User not found.'}), 404
    return jsonify(dict(user))


@api_bp.route('/auth/switch-role', methods=['POST'])
@login_required()
def api_switch_role():
    data = request.get_json(silent=True) or request.form
    requested_role = (data.get('role') or '').strip()

    available_roles = get_user_roles(session['user_id'],session['school_id'],default_role=session['user_type'],query_fn=query)
    session['available_roles'] = available_roles
    if requested_role not in available_roles:
        return jsonify({'error': 'That role is not assigned to this account.'}), 400

    previous_role = session.get('user_type')
    session['user_type'] = requested_role
    session['platform_mode'] = False

    return jsonify({
        'success': True,
        'message': f'Switched to {requested_role}.',
        'user_type': requested_role,
    })
