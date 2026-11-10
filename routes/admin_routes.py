from flask import Blueprint, make_response, render_template, request, redirect, url_for, flash, jsonify, session
from datetime import datetime, date
from database.connection import query, transaction, transaction_with_insert_id, hash_password
from routes.auth_routes import login_required, log_activity

admin_bp = Blueprint('admin', __name__, url_prefix='/admin')

@admin_bp.route('/dashboard')
@login_required(['IT_Admin'])
def dashboard():
    school_id = session.get('school_id', 1)
    stats = {
        'students': query("SELECT COUNT(*) as count FROM students WHERE school_id = %s AND status = 'Active'", (school_id,), fetch_one=True)['count'],
        'teachers': query("SELECT COUNT(*) as count FROM teachers WHERE school_id = %s", (school_id,), fetch_one=True)['count'],
        'sections': query("SELECT COUNT(*) as count FROM sections sec JOIN grades g ON sec.grade_id = g.id WHERE g.school_id = %s", (school_id,), fetch_one=True)['count'],
        'pending': query("SELECT COUNT(*) as count FROM students WHERE school_id = %s AND status = 'PendingLogin'", (school_id,), fetch_one=True)['count']
    }

    recent_activity = query(
        """SELECT al.*, u.username
           FROM activity_log al
           JOIN users u ON al.user_id = u.id
           WHERE al.school_id = %s
           ORDER BY al.logged_at DESC LIMIT 10""",
        (school_id,),
        fetch=True
    )

    pending_students = query(
        """SELECT s.*, sec.name as section_name, g.name as grade_name
           FROM students s
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           WHERE s.school_id = %s AND s.status = 'PendingLogin'
           ORDER BY s.admission_date DESC""",
        (school_id,),
        fetch=True
    )

    return render_template('admin/dashboard.html', stats=stats, recent_activity=recent_activity, pending_students=pending_students)

def get_user_management_context():
    school_id = session.get('school_id', 1)
    role_filter = request.args.get('role', '').strip()
    search_term = request.args.get('q', '').strip()
    subject_filter = request.args.get('subject', '').strip()
    section_filter = request.args.get('section_id', type=int)

    filters = ["u.school_id = %s"]
    filter_params = [school_id]
    if role_filter in {'Teacher', 'Student'}:
        filters.append("u.user_type = %s")
        filter_params.append(role_filter)
    if search_term:
        search_pattern = f"%{search_term}%"
        filters.append(
            """(u.username LIKE %s OR u.email LIKE %s
               OR COALESCE(ia.name, gr.name, p.name, f.name, t.name, s.name) LIKE %s
               OR t.subject LIKE %s OR s.student_system_id LIKE %s
               OR s.roll_number LIKE %s OR g.name LIKE %s OR sec.name LIKE %s)"""
        )
        filter_params.extend([search_pattern] * 8)
    if subject_filter:
        filters.append("u.user_type = 'Teacher' AND t.subject = %s")
        filter_params.append(subject_filter)
    if section_filter:
        filters.append("u.user_type = 'Student' AND s.section_id = %s")
        filter_params.append(section_filter)

    where_clause = f"WHERE {' AND '.join(filters)}" if filters else ""
    all_users = query(
        """SELECT u.*,
              COALESCE(ia.name, gr.name, p.name, f.name, t.name, s.name) AS full_name,
              CASE
                  WHEN u.user_type = 'IT_Admin' THEN ia.role
                  WHEN u.user_type = 'Teacher' THEN t.subject
                  WHEN u.user_type = 'Student' THEN CONCAT(g.name, ' - ', sec.name)
                  ELSE NULL
              END AS role_info,
              s.status AS student_status, s.student_system_id, s.roll_number
           FROM users u
           LEFT JOIN it_admins ia ON u.id = ia.user_id
           LEFT JOIN gr_office gr ON u.id = gr.user_id
           LEFT JOIN principals p ON u.id = p.user_id
           LEFT JOIN fa f ON u.id = f.user_id
           LEFT JOIN teachers t ON u.id = t.user_id
           LEFT JOIN students s ON u.id = s.user_id
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           {where_clause}
           ORDER BY u.created_at DESC""".format(where_clause=where_clause),
        tuple(filter_params),
        fetch=True
    )
    teacher_subjects = query(
        """SELECT DISTINCT subject FROM teachers
           WHERE school_id = %s AND subject IS NOT NULL AND TRIM(subject) <> ''
           ORDER BY subject""",
        (school_id,),
        fetch=True
    )
    sections = query(
        """SELECT sec.id, sec.name, sec.grade_id, g.name AS grade_name
           FROM sections sec JOIN grades g ON sec.grade_id = g.id
           WHERE g.school_id = %s
           ORDER BY g.name, sec.name""",
        (school_id,),
        fetch=True
    )
    approved_admissions = query(
        """SELECT id, application_ref, applicant_name, contact_phone, email, applied_grade_id,
                  (SELECT g.name FROM grades g WHERE g.id = admission_applications.applied_grade_id) AS grade_name
           FROM admission_applications
           WHERE school_id = %s AND status = 'Approved' AND student_id IS NULL
           ORDER BY submitted_at""",
        (school_id,),
        fetch=True
    )
    return {
        'users': all_users or [],
        'sections': sections or [],
        'approved_admissions': approved_admissions or [],
        'teacher_subjects': teacher_subjects or [],
        'user_filters': {
            'role': role_filter,
            'q': search_term,
            'subject': subject_filter,
            'section_id': section_filter
        }
    }

@admin_bp.route('/users')
@login_required(['IT_Admin'])
def users():
    return render_template('admin/users.html', **get_user_management_context())

@admin_bp.route('/create-user', methods=['POST'])
@login_required(['IT_Admin'])
def create_user():
    username = request.form.get('username', '').strip()
    password = request.form.get('password', '')
    user_type = request.form.get('user_type')
    email = request.form.get('email', '').strip()
    phone = request.form.get('phone', '').strip()
    name = request.form.get('name', '').strip()
    admission_application_id = request.form.get('admission_application_id', type=int)
    admission = None
    valid_roles = {'IT_Admin', 'GR_Office', 'Principal', 'FA', 'Teacher', 'Student'}

    if not all([username, password, user_type, name]) or user_type not in valid_roles:
        flash('All required fields must be filled.', 'danger')
        return redirect(url_for('admin.users'))

    if admission_application_id:
        if user_type != 'Student':
            flash('An approved admission can only be linked to a Student account.', 'danger')
            return redirect(url_for('admin.users'))
        admission = query(
            """SELECT * FROM admission_applications
               WHERE id = %s AND school_id = %s
                 AND status = 'Approved' AND student_id IS NULL""",
            (admission_application_id, session.get('school_id', 1)),
            fetch_one=True
        )
        if not admission:
            flash('This admission is no longer approved for enrollment.', 'danger')
            return redirect(url_for('admin.users'))

        section_id = request.form.get('section_id', type=int)
        roll_number = request.form.get('roll_number', '').strip()
        section = query(
            """SELECT sec.id, CONCAT(g.name, ' - ', sec.name) AS section_label
               FROM sections sec JOIN grades g ON g.id = sec.grade_id
               WHERE sec.id = %s AND sec.grade_id = %s AND g.school_id = %s""",
            (section_id, admission['applied_grade_id'], session.get('school_id', 1)),
            fetch_one=True
        )
        if not section or not roll_number:
            flash('Choose a section in the applicant’s requested grade and enter a roll number.', 'danger')
            return redirect(url_for('admin.users'))
        if query(
            """SELECT st.id FROM students st
               JOIN sections sec ON sec.id = st.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE st.section_id = %s AND st.roll_number = %s
                 AND g.school_id = %s""",
            (section_id, roll_number, session.get('school_id', 1)),
            fetch_one=True
        ):
            flash('Roll number already exists in this section.', 'danger')
            return redirect(url_for('admin.users'))

        name = admission['applicant_name']
        email = admission.get('email') or email
        phone = admission['contact_phone']

    if user_type == 'Student' and not admission:
        section_id = request.form.get('section_id', type=int)
        if section_id and not query(
            """SELECT sec.id FROM sections sec
               JOIN grades g ON g.id = sec.grade_id
               WHERE sec.id = %s AND g.school_id = %s""",
            (section_id, session.get('school_id', 1)),
            fetch_one=True
        ):
            flash('Choose a section in your school.', 'danger')
            return redirect(url_for('admin.users'))

    # Check username exists
    if query(
        "SELECT id FROM users WHERE school_id = %s AND username = %s",
        (session.get('school_id', 1), username),
        fetch_one=True
    ):
        flash('Username already exists.', 'danger')
        return redirect(url_for('admin.users'))

    hashed = hash_password(password)
    role_queries = {
        'IT_Admin': ("INSERT INTO it_admins (user_id, name, phone, role) VALUES (%s, %s, %s, %s)",
                     lambda user_id: (user_id, name, phone, 'System Administrator')),
        'GR_Office': ("INSERT INTO gr_office (user_id, name, phone) VALUES (%s, %s, %s)",
                      lambda user_id: (user_id, name, phone)),
        'Principal': ("INSERT INTO principals (user_id, name, phone) VALUES (%s, %s, %s)",
                      lambda user_id: (user_id, name, phone)),
        'FA': ("INSERT INTO fa (user_id, name, phone) VALUES (%s, %s, %s)",
               lambda user_id: (user_id, name, phone)),
        'Teacher': ("INSERT INTO teachers (school_id, user_id, name, subject, qualification, phone, email, hire_date) VALUES (%s, %s, %s, %s, %s, %s, %s, %s)",
                    lambda user_id: (session.get('school_id', 1), user_id, name, request.form.get('subject', ''),
                                     request.form.get('qualification', ''), phone, email,
                                     request.form.get('hire_date', '') or None)),
        'Student': ("INSERT INTO students (school_id, user_id, student_system_id, name, father_name, section_id, roll_number, dob, gender, address, parent_contact, admission_date, status) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
                    lambda user_id: (
                        session.get('school_id', 1), user_id, f"SS-{datetime.now().year}-{user_id:04d}", name,
                        admission['guardian_name'] if admission else request.form.get('father_name', ''),
                        request.form.get('section_id') or None,
                        request.form.get('roll_number', ''),
                        admission['dob'] if admission else request.form.get('dob') or None,
                        admission['gender'] if admission else request.form.get('gender'),
                        admission['address'] if admission else request.form.get('address', ''),
                        admission['guardian_phone'] if admission else request.form.get('parent_contact', ''),
                        datetime.now().date(), 'PendingLogin'
                    ))
    }

    role_sql, role_params = role_queries[user_type]
    account_writes = [
        (
            """INSERT INTO users
               (school_id, username, password, user_type, email, phone)
               VALUES (%s, %s, %s, %s, %s, %s)""",
            (session.get('school_id', 1), username, hashed, user_type, email, phone)
        ),
        (role_sql, role_params),
    ]
    if admission:
        account_writes.append((
            """UPDATE admission_applications
               SET status = 'Enrolled', student_id = (
                       SELECT id FROM students WHERE user_id = %s
                   ), enrolled_by = %s, enrolled_at = NOW(), access_token_hash = NULL
               WHERE id = %s AND school_id = %s
                 AND status = 'Approved' AND student_id IS NULL""",
            lambda user_id: (
                user_id, session['user_id'], admission_application_id,
                session.get('school_id', 1)
            )
        ))
    if admission:
        user_id = transaction_with_insert_id(account_writes, require_affected_rows=True)
    else:
        user_id = transaction_with_insert_id(account_writes)
    if not user_id:
        flash('Failed to create user. No account changes were saved.', 'danger')
        return redirect(url_for('admin.users'))

    if user_type == 'Teacher':
        for fa in query(
            """SELECT f.user_id FROM fa f
               JOIN users u ON u.id = f.user_id
               WHERE u.school_id = %s""",
            (session.get('school_id', 1),),
            fetch=True
        ) or []:
            query(
                "INSERT INTO notifications (user_id, message, type, link) VALUES (%s, %s, %s, %s)",
                (fa['user_id'], f'New teacher {name} added. Please assign courses.', 'info', url_for('fa.assign_courses'))
            )
    elif user_type == 'Student':
        for user in query(
            """SELECT user_id FROM users
               WHERE school_id = %s AND user_type IN ('IT_Admin', 'GR_Office')""",
            (session.get('school_id', 1),),
            fetch=True
        ) or []:
            query(
                "INSERT INTO notifications (user_id, message, type, link) VALUES (%s, %s, %s, %s)",
                (
                    user['user_id'],
                    f'New student {name} enrolled. Login pending.',
                    'info',
                    url_for('admission.gr_admissions') if admission else url_for('admin.users')
                )
            )

    log_activity(session['user_id'], 'CREATE_USER', f'Created {user_type}: {username}')
    if admission:
        log_activity(
            session['user_id'],
            'ADMISSION_ENROLLED',
            f'Enrolled approved admission application {admission_application_id}'
        )
    flash(f'{user_type} created successfully.', 'success')
    section_label = None
    if user_type == 'Student' and request.form.get('section_id'):
        if admission:
            section_label = section.get('section_label')
        else:
            section_result = query(
                """SELECT CONCAT(g.name, ' - ', sec.name) AS section_label
                   FROM sections sec JOIN grades g ON g.id = sec.grade_id
                   WHERE sec.id = %s AND g.school_id = %s""",
                (request.form.get('section_id', type=int), session.get('school_id', 1)),
                fetch_one=True
            )
            section_label = section_result.get('section_label') if section_result else None
    response = make_response(render_template(
        'admin/account_created.html',
        account={
            'user_id': user_id,
            'name': name,
            'username': username,
            'password': password,
            'phone': phone,
            'user_type': user_type,
            'student_id': f"SS-{datetime.now().year}-{user_id:04d}" if user_type == 'Student' else None,
            'section': section_label,
            'roll_number': request.form.get('roll_number', '').strip() if user_type == 'Student' else None,
            'login_pending': user_type == 'Student',
        }
    ))
    response.headers['Cache-Control'] = 'no-store, max-age=0'
    response.headers['Pragma'] = 'no-cache'
    return response

@admin_bp.route('/activate-student/<int:student_id>', methods=['POST'])
@login_required(['IT_Admin'])
def activate_student(student_id):
    school_id = session.get('school_id', 1)
    student = query(
        "SELECT * FROM students WHERE id = %s AND school_id = %s",
        (student_id, school_id),
        fetch_one=True
    )
    if student:
        query(
            "UPDATE students SET status = 'Active' WHERE id = %s AND school_id = %s",
            (student_id, school_id)
        )
        query(
            "UPDATE users SET is_active = 1 WHERE id = %s AND school_id = %s",
            (student['user_id'], school_id)
        )

        # Notify GR Office
        gr_users = query(
            """SELECT gr.user_id FROM gr_office gr
               JOIN users u ON u.id = gr.user_id
               WHERE u.school_id = %s""",
            (school_id,),
            fetch=True
        )
        for gr in gr_users:
            query(
                "INSERT INTO notifications (user_id, message, type, link) VALUES (%s, %s, %s, %s)",
                (gr['user_id'], f'Login activated for student {student["name"]}', 'success', url_for('gr.dashboard'))
            )

        log_activity(session['user_id'], 'ACTIVATE_STUDENT', f'Activated student {student["name"]}')
        flash('Student activated successfully.', 'success')
    else:
        flash('Student not found.', 'danger')
    return redirect(url_for('admin.dashboard'))

@admin_bp.route('/toggle-user/<int:user_id>', methods=['POST'])
@login_required(['IT_Admin'])
def toggle_user(user_id):
    school_id = session.get('school_id', 1)
    user = query(
        "SELECT is_active FROM users WHERE id = %s AND school_id = %s",
        (user_id, school_id),
        fetch_one=True
    )
    if user:
        new_status = 0 if user['is_active'] else 1
        query(
            "UPDATE users SET is_active = %s WHERE id = %s AND school_id = %s",
            (new_status, user_id, school_id)
        )
        log_activity(session['user_id'], 'TOGGLE_USER', f'User {user_id} set to {"active" if new_status else "inactive"}')
        flash('User status updated.', 'success')
    return redirect(url_for('admin.users'))

@admin_bp.route('/reset-password/<int:user_id>', methods=['POST'])
@login_required(['IT_Admin'])
def reset_password(user_id):
    new_password = request.form.get('new_password', '')
    confirm_password = request.form.get('confirm_password', '')
    school_id = session.get('school_id', 1)
    user = query(
        "SELECT id, username FROM users WHERE id = %s AND school_id = %s",
        (user_id, school_id),
        fetch_one=True
    )

    if not user:
        flash('User not found.', 'danger')
        return redirect(url_for('admin.users'))

    if len(new_password) < 6:
        flash('Password must be at least 6 characters.', 'danger')
        return redirect(url_for('admin.users'))
    if new_password != confirm_password:
        flash('Passwords do not match.', 'danger')
        return redirect(url_for('admin.users'))

    query(
        "UPDATE users SET password = %s WHERE id = %s AND school_id = %s",
        (hash_password(new_password), user_id, school_id)
    )
    log_activity(session['user_id'], 'RESET_PASSWORD', f'Reset password for user {user_id}')
    flash('Password reset. Share the temporary password with the user and ask them to change it after signing in.', 'success')
    response = make_response(render_template(
        'admin/users.html',
        **get_user_management_context(),
        temporary_password=new_password,
        temporary_password_username=user['username']
    ))
    response.headers['Cache-Control'] = 'no-store, max-age=0'
    response.headers['Pragma'] = 'no-cache'
    return response

@admin_bp.route('/grades-sections')
@login_required(['IT_Admin'])
def grades_sections():
    school_id = session.get('school_id', 1)
    grades = query(
        """SELECT g.*, COUNT(s.id) as section_count,
              (SELECT COUNT(*) FROM students st JOIN sections se ON st.section_id = se.id
               WHERE se.grade_id = g.id AND st.school_id = g.school_id) as student_count
           FROM grades g
           LEFT JOIN sections s ON g.id = s.grade_id
           WHERE g.school_id = %s
           GROUP BY g.id
           ORDER BY g.name""",
        (school_id,),
        fetch=True
    )

    sections = query(
        """SELECT s.*, g.name as grade_name,
              (SELECT COUNT(*) FROM students st WHERE st.section_id = s.id) as student_count
           FROM sections s
           JOIN grades g ON s.grade_id = g.id
           WHERE g.school_id = %s
           ORDER BY g.name, s.name""",
        (school_id,),
        fetch=True
    )

    return render_template('admin/grades_sections.html', grades=grades, sections=sections)

@admin_bp.route('/create-grade', methods=['POST'])
@login_required(['IT_Admin'])
def create_grade():
    name = request.form.get('name', '').strip()
    if name:
        query(
            "INSERT INTO grades (school_id, name, created_by) VALUES (%s, %s, %s)",
            (session.get('school_id', 1), name, session['user_id'])
        )
        log_activity(session['user_id'], 'CREATE_GRADE', f'Created grade: {name}')
        flash('Grade created successfully.', 'success')
    return redirect(url_for('admin.grades_sections'))

@admin_bp.route('/create-section', methods=['POST'])
@login_required(['IT_Admin'])
def create_section():
    grade_id = request.form.get('grade_id')
    name = request.form.get('name', '').strip()
    capacity = request.form.get('capacity', 40)
    if grade_id and name:
        if not query(
            "SELECT id FROM grades WHERE id = %s AND school_id = %s",
            (grade_id, session.get('school_id', 1)),
            fetch_one=True
        ):
            flash('Choose a grade in your school.', 'danger')
            return redirect(url_for('admin.grades_sections'))
        query("INSERT INTO sections (grade_id, name, capacity) VALUES (%s, %s, %s)", (grade_id, name, capacity))
        log_activity(session['user_id'], 'CREATE_SECTION', f'Created section: {name} for grade {grade_id}')
        flash('Section created successfully.', 'success')
    return redirect(url_for('admin.grades_sections'))

@admin_bp.route('/subjects')
@login_required(['IT_Admin'])
def subjects():
    school_id = session.get('school_id', 1)
    subjects_list = query(
        """SELECT s.*, g.name as grade_name,
              (SELECT COUNT(*) FROM subject_teachers st WHERE st.subject_id = s.id) as teacher_count
           FROM subjects s
           JOIN grades g ON s.grade_id = g.id
           WHERE g.school_id = %s
           ORDER BY g.id, s.subject_name""",
        (school_id,),
        fetch=True
    ) or []
    grades = query(
        """SELECT g.*,
                  (SELECT COUNT(*) FROM sections sec WHERE sec.grade_id = g.id) as section_count
           FROM grades g
           WHERE g.school_id = %s
           ORDER BY g.id""",
        (school_id,),
        fetch=True
    ) or []

    grade_groups = []
    group_map = {}
    for grade in grades:
        group = {
            'grade': grade,
            'subjects': [],
            'teacher_total': 0,
            'theory_count': 0,
            'practical_count': 0,
        }
        group_map[grade['id']] = group
        grade_groups.append(group)

    for subject in subjects_list:
        group = group_map.get(subject['grade_id'])
        if not group:
            continue
        group['subjects'].append(subject)
        group['teacher_total'] += int(subject.get('teacher_count') or 0)
        if subject.get('type') == 'Practical':
            group['practical_count'] += 1
        else:
            group['theory_count'] += 1

    for group in grade_groups:
        group['subject_count'] = len(group['subjects'])

    subject_totals = {
        'subjects': len(subjects_list),
        'classes': len(grade_groups),
        'theory': sum(group['theory_count'] for group in grade_groups),
        'practical': sum(group['practical_count'] for group in grade_groups),
    }

    return render_template(
        'admin/subjects.html',
        grade_groups=grade_groups,
        subject_totals=subject_totals,
        grades=grades
    )

@admin_bp.route('/create-subject', methods=['POST'])
@login_required(['IT_Admin'])
def create_subject():
    subject_name = request.form.get('subject_name', '').strip()
    grade_id = request.form.get('grade_id')
    subject_type = request.form.get('type', 'Theory')
    description = request.form.get('description', '')
    if subject_name and grade_id:
        if not query(
            "SELECT id FROM grades WHERE id = %s AND school_id = %s",
            (grade_id, session.get('school_id', 1)),
            fetch_one=True
        ):
            flash('Choose a grade in your school.', 'danger')
            return redirect(url_for('admin.subjects'))
        query("INSERT INTO subjects (subject_name, grade_id, type, description) VALUES (%s, %s, %s, %s)",
              (subject_name, grade_id, subject_type, description))
        log_activity(session['user_id'], 'CREATE_SUBJECT', f'Created subject: {subject_name}')
        flash('Subject created successfully.', 'success')
    return redirect(url_for('admin.subjects'))

@admin_bp.route('/audit-log')
@login_required(['IT_Admin'])
def audit_log():
    school_id = session.get('school_id', 1)
    logs = query(
        """SELECT al.*, u.username
           FROM activity_log al
           JOIN users u ON al.user_id = u.id
           WHERE al.school_id = %s
           ORDER BY al.logged_at DESC""",
        (school_id,),
        fetch=True
    )
    return render_template('admin/audit_log.html', logs=logs)

@admin_bp.route('/override-attendance', methods=['GET', 'POST'])
@login_required(['IT_Admin'])
def override_attendance():
    school_id = session.get('school_id', 1)
    sections = query(
        """SELECT s.*, g.name as grade_name
           FROM sections s
           JOIN grades g ON s.grade_id = g.id
           WHERE g.school_id = %s
           ORDER BY g.name, s.name""",
        (school_id,),
        fetch=True
    )

    attendance_records = []
    selected_date = request.form.get('date', request.args.get('date', date.today().isoformat()))
    section_id = request.form.get('section_id') or request.args.get('section_id')
    subject_id = request.form.get('subject_id') or request.args.get('subject_id')

    if request.method == 'POST':
        if 'save_override' in request.form:
            if not (section_id and selected_date and subject_id):
                flash('Section, date, and subject are required.', 'danger')
            else:
                existing_records = query(
                    """SELECT a.id, a.student_id, a.status
                       FROM attendance a
                       JOIN sections sec ON sec.id = a.section_id
                       JOIN grades g ON g.id = sec.grade_id
                       JOIN subjects sub ON sub.id = a.subject_id
                       WHERE a.section_id = %s AND a.date = %s AND a.subject_id = %s
                         AND g.school_id = %s AND sub.grade_id = g.id""",
                    (section_id, selected_date, subject_id, school_id),
                    fetch=True
                )
                valid_statuses = {'Present', 'Absent', 'Late', 'Leave'}
                updates = []
                for rec in (existing_records or []):
                    new_status = request.form.get(f"status_{rec['id']}")
                    if new_status and new_status in valid_statuses and new_status != rec['status']:
                        updates.append((
                            """UPDATE attendance a SET status = %s, marked_at = NOW()
                               WHERE a.id = %s AND EXISTS (
                                   SELECT 1 FROM sections sec
                                   JOIN grades g ON g.id = sec.grade_id
                                   WHERE sec.id = a.section_id AND g.school_id = %s
                               )""",
                            (new_status, rec['id'], school_id)
                        ))

                if updates:
                    success = transaction(updates)
                    if success:
                        log_activity(session['user_id'], 'OVERRIDE_ATTENDANCE',
                                     f'Overrode {len(updates)} record(s) for section {section_id}, subject {subject_id}, date {selected_date}')
                        flash(f'Attendance overrides saved successfully ({len(updates)} record(s) updated).', 'success')
                    else:
                        flash('Failed to save attendance overrides.', 'danger')
                else:
                    flash('No attendance status changes were detected to save.', 'info')

    if section_id and selected_date and subject_id:
        attendance_records = query(
            """SELECT a.*, st.name as student_name, st.roll_number, s.name as section_name, sub.subject_name, t.name as teacher_name
               FROM attendance a
               JOIN students st ON a.student_id = st.id
               JOIN sections s ON a.section_id = s.id
               JOIN subjects sub ON a.subject_id = sub.id
               JOIN teachers t ON a.teacher_id = t.id
               WHERE a.section_id = %s AND a.date = %s AND a.subject_id = %s
                 AND g.school_id = %s
               ORDER BY st.roll_number""",
            (section_id, selected_date, subject_id, school_id),
            fetch=True
        )

    subjects = query(
        """SELECT sub.* FROM subjects sub
           JOIN grades g ON g.id = sub.grade_id
           WHERE g.school_id = %s ORDER BY sub.subject_name""",
        (school_id,),
        fetch=True
    )
    return render_template('admin/override_attendance.html', sections=sections, subjects=subjects,
                         attendance_records=attendance_records, today=date.today().isoformat(),
                         selected_section=section_id, selected_subject=subject_id, selected_date=selected_date)

@admin_bp.route('/api/students-by-section/<int:section_id>')
@login_required(['IT_Admin'])
def api_students_by_section(section_id):
    students = query(
        """SELECT id, name, roll_number
           FROM students
           WHERE section_id = %s AND school_id = %s AND status = 'Active'
           ORDER BY roll_number""",
        (section_id, session.get('school_id', 1)),
        fetch=True
    )
    return jsonify(students)

@admin_bp.route('/api/subjects-by-section/<int:section_id>')
@login_required(['IT_Admin'])
def api_subjects_by_section(section_id):
    subjects_list = query(
        """SELECT DISTINCT sub.id, sub.subject_name
           FROM subjects sub
           JOIN subject_teachers st ON sub.id = st.subject_id
           JOIN grades g ON g.id = sub.grade_id
           WHERE st.section_id = %s AND g.school_id = %s
           ORDER BY sub.subject_name""",
        (section_id, session.get('school_id', 1)),
        fetch=True
    )
    return jsonify(subjects_list)

# =============================================================================
# PLATFORM SUPER ADMIN - MULTI-SCHOOL MANAGEMENT & SWITCHER
# =============================================================================

def super_admin_required():
    """Verify that current logged-in user is a Platform Super Administrator."""
    return bool(session.get('user_id') and session.get('user_type') == 'IT_Admin' and session.get('is_super_admin'))


@admin_bp.route('/schools')
@login_required(['IT_Admin'])
def schools():
    """View all registered schools, aggregate statistics, and school creation hub."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    session['platform_mode'] = True

    schools_list = query(
        """SELECT s.*,
                  (SELECT COUNT(*) FROM users u WHERE u.school_id = s.id) as user_count,
                  (SELECT COUNT(*) FROM students st WHERE st.school_id = s.id) as student_count,
                  (SELECT COUNT(*) FROM teachers t WHERE t.school_id = s.id) as teacher_count,
                  (SELECT u.username FROM users u WHERE u.school_id = s.id AND u.user_type = 'IT_Admin' ORDER BY u.id ASC LIMIT 1) as admin_username
           FROM schools s
           ORDER BY s.id ASC""",
        fetch=True
    ) or []

    platform_stats = {
        'total_schools': len(schools_list),
        'active_schools': sum(1 for s in schools_list if s.get('status') == 'Active'),
        'total_students': sum(int(s.get('student_count') or 0) for s in schools_list),
        'total_teachers': sum(int(s.get('teacher_count') or 0) for s in schools_list),
    }

    return render_template('admin/schools.html', schools=schools_list, platform_stats=platform_stats)


@admin_bp.route('/schools/<int:school_id>')
@login_required(['IT_Admin'])
def school_detail(school_id):
    """Read-only operations view for a single school: activity, people, classes."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    session['platform_mode'] = True

    school = query("SELECT * FROM schools WHERE id = %s", (school_id,), fetch_one=True)
    if not school:
        flash('School not found.', 'danger')
        return redirect(url_for('admin.schools'))

    def count(sql, params=(school_id,)):
        row = query(sql, params, fetch_one=True)
        return int(row['count']) if row and row.get('count') is not None else 0

    stats = {
        'users': count("SELECT COUNT(*) as count FROM users WHERE school_id = %s"),
        'active_users': count("SELECT COUNT(*) as count FROM users WHERE school_id = %s AND is_active = 1"),
        'students': count("SELECT COUNT(*) as count FROM students WHERE school_id = %s AND status = 'Active'"),
        'teachers': count("SELECT COUNT(*) as count FROM teachers WHERE school_id = %s"),
        'classes': count(
            "SELECT COUNT(*) as count FROM sections sec JOIN grades g ON sec.grade_id = g.id WHERE g.school_id = %s"
        ),
        'pending_admissions': count(
            "SELECT COUNT(*) as count FROM admission_applications WHERE school_id = %s AND status = 'Pending'"
        ),
        'notices': count(
            "SELECT COUNT(*) as count FROM announcements WHERE school_id = %s AND is_active = 1"
        ),
        'library_books': count(
            "SELECT COUNT(*) as count FROM library_books WHERE school_id = %s"
        ),
    }

    representative = query(
        """SELECT u.id, u.username, u.email, u.phone, u.last_login, ia.name
           FROM users u
           LEFT JOIN it_admins ia ON ia.user_id = u.id
           WHERE u.school_id = %s AND u.user_type = 'IT_Admin' AND u.is_super_admin = 0
           ORDER BY u.id ASC LIMIT 1""",
        (school_id,),
        fetch_one=True
    )

    recent_activity = query(
        """SELECT al.id, al.action, al.details, al.ip_address, al.logged_at,
                  u.username, u.user_type
           FROM activity_log al
           JOIN users u ON al.user_id = u.id
           WHERE al.school_id = %s
           ORDER BY al.logged_at DESC LIMIT 25""",
        (school_id,),
        fetch=True
    ) or []

    staff = query(
        """SELECT u.id, u.username, u.user_type, u.email, u.phone, u.is_active,
                  u.last_login,
                  COALESCE(ia.name, gr.name, p.name, f.name, t.name, st.name, u.username) AS full_name
           FROM users u
           LEFT JOIN it_admins ia ON ia.user_id = u.id
           LEFT JOIN gr_office gr ON gr.user_id = u.id
           LEFT JOIN principals p ON p.user_id = u.id
           LEFT JOIN fa f ON f.user_id = u.id
           LEFT JOIN teachers t ON t.user_id = u.id
           LEFT JOIN students st ON st.user_id = u.id
           WHERE u.school_id = %s
           ORDER BY FIELD(u.user_type, 'IT_Admin', 'Principal', 'GR_Office', 'FA', 'Teacher', 'Student'),
                    u.username
           LIMIT 200""",
        (school_id,),
        fetch=True
    ) or []

    admissions = query(
        """SELECT aa.id, aa.application_ref, aa.applicant_name, aa.status,
                  aa.submitted_at, g.name AS grade_name
           FROM admission_applications aa
           LEFT JOIN grades g ON g.id = aa.applied_grade_id
           WHERE aa.school_id = %s
           ORDER BY aa.submitted_at DESC LIMIT 10""",
        (school_id,),
        fetch=True
    ) or []

    classes = query(
        """SELECT g.name AS grade_name,
                  COUNT(DISTINCT sec.id) AS section_count,
                  COUNT(DISTINCT st.id) AS student_count
           FROM grades g
           LEFT JOIN sections sec ON sec.grade_id = g.id
           LEFT JOIN students st ON st.section_id = sec.id AND st.status = 'Active'
           WHERE g.school_id = %s
           GROUP BY g.id, g.name
           ORDER BY g.name""",
        (school_id,),
        fetch=True
    ) or []

    return render_template(
        'admin/school_detail.html',
        school=school,
        stats=stats,
        representative=representative,
        recent_activity=recent_activity,
        staff=staff,
        admissions=admissions,
        classes=classes,
    )


@admin_bp.route('/platform/activity')
@login_required(['IT_Admin'])
def platform_activity():
    """Global activity feed across every school."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    session['platform_mode'] = True

    school_filter = request.args.get('school_id', type=int)
    action_filter = request.args.get('action', '').strip()

    filters = []
    params = []
    if school_filter:
        filters.append('al.school_id = %s')
        params.append(school_filter)
    if action_filter:
        filters.append('al.action LIKE %s')
        params.append(f'%{action_filter}%')
    where_clause = ('WHERE ' + ' AND '.join(filters)) if filters else ''

    logs = query(
        f"""SELECT al.id, al.school_id, al.action, al.details, al.ip_address, al.logged_at,
                   u.username, u.user_type,
                   s.name AS school_name, s.code AS school_code
            FROM activity_log al
            JOIN users u ON al.user_id = u.id
            LEFT JOIN schools s ON s.id = al.school_id
            {where_clause}
            ORDER BY al.logged_at DESC
            LIMIT 200""",
        tuple(params),
        fetch=True
    ) or []

    schools_list = query("SELECT id, name, code FROM schools ORDER BY name", fetch=True) or []
    actions = query("SELECT DISTINCT action FROM activity_log ORDER BY action", fetch=True) or []

    return render_template(
        'admin/platform_activity.html',
        logs=logs,
        schools=schools_list,
        actions=actions,
        selected_school=school_filter,
        action_filter=action_filter,
    )


@admin_bp.route('/platform/reports')
@login_required(['IT_Admin'])
def platform_reports():
    """Cross-school report overview for the platform administrator."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    session['platform_mode'] = True

    schools_list = query(
        """SELECT s.id, s.name, s.code, s.status,
                  (SELECT COUNT(*) FROM students st
                     WHERE st.school_id = s.id AND st.status = 'Active') AS student_count,
                  (SELECT COUNT(*) FROM teachers t
                     WHERE t.school_id = s.id) AS teacher_count,
                  (SELECT COUNT(*) FROM sections sec
                     JOIN grades g ON g.id = sec.grade_id
                     WHERE g.school_id = s.id) AS section_count,
                  (SELECT COUNT(*) FROM admission_applications aa
                     WHERE aa.school_id = s.id AND aa.status = 'Pending') AS pending_admissions,
                  (SELECT ROUND(SUM(a.status = 'Present') / NULLIF(COUNT(*), 0) * 100, 1)
                     FROM attendance a
                     JOIN students st ON st.id = a.student_id
                     WHERE st.school_id = s.id) AS attendance_rate,
                  (SELECT ROUND(AVG(r.marks_obtained / NULLIF(r.total_marks, 0) * 100), 1)
                     FROM results r
                     JOIN students st ON st.id = r.student_id
                     WHERE st.school_id = s.id) AS result_average
           FROM schools s
           ORDER BY s.name""",
        fetch=True
    ) or []

    platform_stats = {
        'schools': len(schools_list),
        'active_schools': sum(1 for row in schools_list if row.get('status') == 'Active'),
        'students': sum(int(row.get('student_count') or 0) for row in schools_list),
        'teachers': sum(int(row.get('teacher_count') or 0) for row in schools_list),
    }

    return render_template(
        'admin/platform_reports.html',
        schools=schools_list,
        platform_stats=platform_stats,
    )


@admin_bp.route('/schools/<int:school_id>/reports')
@login_required(['IT_Admin'])
def school_report(school_id):
    """Read-only teacher and student reports for one school."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    session['platform_mode'] = True

    school = query("SELECT id, name, code, status FROM schools WHERE id = %s", (school_id,), fetch_one=True)
    if not school:
        flash('School not found.', 'danger')
        return redirect(url_for('admin.schools'))

    teachers = query(
        """SELECT t.id, t.name, t.subject, t.qualification, t.phone, t.email, t.hire_date,
                  u.username, u.last_login, u.is_active,
                  (SELECT COUNT(DISTINCT st.subject_id) FROM subject_teachers st
                     WHERE st.teacher_id = t.id) AS subject_count,
                  (SELECT COUNT(DISTINCT st.section_id) FROM subject_teachers st
                     WHERE st.teacher_id = t.id) AS section_count,
                  (SELECT COUNT(*) FROM teacher_attendance ta
                     WHERE ta.teacher_id = t.id) AS attendance_days,
                  (SELECT COUNT(*) FROM teacher_attendance ta
                     WHERE ta.teacher_id = t.id AND ta.status = 'Present') AS present_days
           FROM teachers t
           JOIN users u ON u.id = t.user_id
           WHERE t.school_id = %s
           ORDER BY t.name""",
        (school_id,),
        fetch=True
    ) or []

    students = query(
        """SELECT s.id, s.name, s.student_system_id, s.roll_number, s.status,
                  s.father_name, s.parent_contact, s.gender,
                  g.name AS grade_name, sec.name AS section_name,
                  u.username, u.last_login,
                  (SELECT COUNT(*) FROM attendance a
                     WHERE a.student_id = s.id) AS attendance_days,
                  (SELECT COUNT(*) FROM attendance a
                     WHERE a.student_id = s.id AND a.status = 'Present') AS present_days,
                  (SELECT ROUND(AVG(r.marks_obtained / NULLIF(r.total_marks, 0) * 100), 1)
                     FROM results r WHERE r.student_id = s.id) AS result_average
           FROM students s
           LEFT JOIN sections sec ON sec.id = s.section_id
           LEFT JOIN grades g ON g.id = sec.grade_id
           LEFT JOIN users u ON u.id = s.user_id
           WHERE s.school_id = %s
           ORDER BY g.name, sec.name, s.roll_number, s.name""",
        (school_id,),
        fetch=True
    ) or []

    stats = {
        'teachers': len(teachers),
        'students': len(students),
        'active_students': sum(1 for student in students if student.get('status') == 'Active'),
        'classes': len({(student.get('grade_name'), student.get('section_name')) for student in students
                        if student.get('grade_name')}),
    }

    return render_template(
        'admin/school_report.html',
        school=school,
        teachers=teachers,
        students=students,
        stats=stats,
    )


@admin_bp.route('/schools/<int:school_id>/reset-admin-password', methods=['POST'])
@login_required(['IT_Admin'])
def reset_school_admin_password(school_id):
    """Reset the password of a school's representative (first non-super IT Admin)."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    new_password = request.form.get('new_password', '').strip()
    confirm_password = request.form.get('confirm_password', '').strip()

    school = query("SELECT id, name, code FROM schools WHERE id = %s", (school_id,), fetch_one=True)
    if not school:
        flash('School not found.', 'danger')
        return redirect(url_for('admin.schools'))

    if len(new_password) < 6:
        flash('The new password must be at least 6 characters.', 'danger')
        return redirect(url_for('admin.school_detail', school_id=school_id))
    if new_password != confirm_password:
        flash('The new passwords do not match.', 'danger')
        return redirect(url_for('admin.school_detail', school_id=school_id))

    representative = query(
        """SELECT u.id, u.username
           FROM users u
           WHERE u.school_id = %s AND u.user_type = 'IT_Admin' AND u.is_super_admin = 0
           ORDER BY u.id ASC LIMIT 1""",
        (school_id,),
        fetch_one=True
    )
    if not representative:
        flash('This school has no representative account yet.', 'danger')
        return redirect(url_for('admin.school_detail', school_id=school_id))

    query(
        "UPDATE users SET password = %s, is_active = 1 WHERE id = %s AND school_id = %s",
        (hash_password(new_password), representative['id'], school_id)
    )
    log_activity(
        session['user_id'],
        'RESET_SCHOOL_ADMIN_PASSWORD',
        f"Reset password for '{representative['username']}' of school '{school['name']}' ({school['code']})",
        school_id=school_id
    )
    flash(f"Password updated for '{representative['username']}' of {school['name']}.", 'success')
    return redirect(url_for('admin.school_detail', school_id=school_id))


@admin_bp.route('/schools/create', methods=['POST'])
@login_required(['IT_Admin'])
def create_school_route():
    """Provision a new school with an initial IT Admin."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    name = request.form.get('name', '').strip()
    code = request.form.get('code', '').strip().upper()
    admin_name = request.form.get('admin_name', '').strip()
    admin_username = request.form.get('admin_username', '').strip()
    admin_password = request.form.get('admin_password', '').strip()
    admin_email = request.form.get('admin_email', '').strip() or None
    admin_phone = request.form.get('admin_phone', '').strip() or None
    contact_email = request.form.get('contact_email', '').strip() or None
    contact_phone = request.form.get('contact_phone', '').strip() or None
    address = request.form.get('address', '').strip() or None

    if not name or not code or not admin_username or not admin_password:
        flash('School Name, Code, Admin Username, and Admin Password are required.', 'danger')
        return redirect(url_for('admin.schools'))

    from database.manage_schools import create_school
    school_id = create_school(
        name=name,
        code=code,
        admin_username=admin_username,
        admin_password=admin_password,
        admin_name=admin_name,
        admin_email=admin_email,
        admin_phone=admin_phone,
        contact_email=contact_email,
        contact_phone=contact_phone,
        address=address
    )

    if school_id:
        log_activity(session['user_id'], 'CREATE_SCHOOL', f"Created school '{name}' ({code}) with admin '{admin_username}'", school_id=school_id)
        flash(f"School '{name}' (Code: {code}) created successfully! Administrator '{admin_username}' has been provisioned.", 'success')
        return redirect(url_for('admin.school_detail', school_id=school_id))

    flash(f"Failed to create school '{name}'. Code '{code}' may already exist.", 'danger')
    return redirect(url_for('admin.schools'))


@admin_bp.route('/schools/toggle/<int:school_id>', methods=['POST'])
@login_required(['IT_Admin'])
def toggle_school_route(school_id):
    """Toggle active/inactive status of a school."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    school = query("SELECT id, name, code, status FROM schools WHERE id = %s", (school_id,), fetch_one=True)
    if not school:
        flash('School not found.', 'danger')
        return redirect(url_for('admin.schools'))

    new_status = 'Inactive' if school['status'] == 'Active' else 'Active'
    query("UPDATE schools SET status = %s WHERE id = %s", (new_status, school_id))
    log_activity(session['user_id'], 'TOGGLE_SCHOOL', f"Changed status of school '{school['name']}' ({school['code']}) to {new_status}", school_id=school_id)
    flash(f"School '{school['name']}' ({school['code']}) is now {new_status}.", 'success')
    return redirect(url_for('admin.schools'))


@admin_bp.route('/schools/switch/<int:school_id>')
@login_required(['IT_Admin'])
def switch_school(school_id):
    """Switch Platform Admin view context to manage a specific school."""
    if not super_admin_required():
        flash('Access restricted to Platform Administrators.', 'danger')
        return redirect(url_for('admin.dashboard'))

    school = query("SELECT id, name, code, status FROM schools WHERE id = %s", (school_id,), fetch_one=True)
    if not school:
        flash('School not found.', 'danger')
        return redirect(url_for('admin.schools'))

    # Update session context
    session['school_id'] = school['id']
    session['school_code'] = school['code']
    session['school_name'] = school['name']
    session['platform_mode'] = False

    log_activity(session['user_id'], 'SWITCH_SCHOOL', f"Switched context to school '{school['name']}' ({school['code']})")
    flash(f"Switched context to {school['name']} ({school['code']}). You are now managing this school's records.", 'info')
    return redirect(url_for('admin.dashboard'))
