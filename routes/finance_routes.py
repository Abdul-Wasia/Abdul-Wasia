import calendar
from datetime import date, datetime
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

from flask import Blueprint, abort, flash, redirect, request, session, url_for
from utils.mobile_responses import render_template

from database.connection import normalize_month_key, query, transaction, transaction_with_insert_id
from routes.auth_routes import login_required, log_activity
from routes.leave_workflow import load_school_leave_policy


finance_bp = Blueprint('finance', __name__, url_prefix='/finance')

DEFAULT_LEAVE_DAYS = {'Permanent': 20, 'Contract': 10}
DEDUCTION_BASES = {'PerDay', 'PerHalfDay', 'PerClass'}
LEAVE_TYPES = {'FullDay', 'HalfDay'}


def _notify_school_user(user_id, message, notification_type, link, school_id):
    query(
        """INSERT INTO notifications (user_id, message, type, link)
           SELECT u.id, %s, %s, %s FROM users u
           WHERE u.id = %s AND u.school_id = %s""",
        (message, notification_type, link, user_id, school_id)
    )


def _period_dates(month_year):
    try:
        year, month = (int(value) for value in month_year.split('-', 1))
        first = date(year, month, 1)
    except (AttributeError, TypeError, ValueError):
        raise ValueError('Choose a valid payroll month.')
    last = date(year, month, calendar.monthrange(year, month)[1])
    return first, last


def _decimal(value):
    try:
        result = Decimal(str(value or 0))
    except (InvalidOperation, ValueError, TypeError):
        raise ValueError('Salary amounts must be valid numbers.')
    if not result.is_finite() or result < 0:
        raise ValueError('Salary amounts must be a non-negative number.')
    return result


def _class_counts_for_month(classes_by_day, first_day, last_day):
    scheduled_classes = 0
    class_count_by_date = {}
    for day_number in range(first_day.day, last_day.day + 1):
        current_date = date(first_day.year, first_day.month, day_number)
        class_count = int(classes_by_day.get(current_date.weekday(), 0))
        class_count_by_date[current_date] = class_count
        scheduled_classes += class_count
    return scheduled_classes, class_count_by_date


def calculate_leave_deduction(
    leave_records,
    allowance_days,
    deduction_basis,
    monthly_salary,
    working_days_per_month,
    classes_by_weekday,
    first_day,
    last_day,
    attendance_records=(),
):
    """Calculate excess approved leave and FA-recorded absence through a payroll month."""
    salary = _decimal(monthly_salary)
    if deduction_basis not in DEDUCTION_BASES:
        raise ValueError('Choose a valid leave deduction method.')
    if not isinstance(working_days_per_month, int) or not 1 <= working_days_per_month <= 31:
        raise ValueError('Working days per month must be between 1 and 31.')
    if not isinstance(allowance_days, int) or not 0 <= allowance_days <= 366:
        raise ValueError('Annual leave allowance must be between 0 and 366 days.')

    scheduled_classes, class_count_by_date = _class_counts_for_month(
        classes_by_weekday, first_day, last_day
    )
    def normalized_date(value):
        return value.date() if isinstance(value, datetime) else value

    approved_by_date = {
        normalized_date(record['leave_date']): record
        for record in leave_records
        if normalized_date(record['leave_date']) <= last_day
    }
    attendance_by_date = {
        normalized_date(record['date']): record['status']
        for record in attendance_records
        if normalized_date(record['date']) <= last_day
    }

    attendance_counts = {
        'Present': 0,
        'Absent': 0,
        'Late': 0,
        'Leave': 0,
    }
    for attendance_date, status in attendance_by_date.items():
        if first_day <= attendance_date <= last_day and status in attendance_counts:
            attendance_counts[status] += 1

    used_days = Decimal('0')
    month_used = Decimal('0')
    month_excess_by_source = {'attendance': Decimal('0'), 'approved_leave': Decimal('0')}
    excess_classes_by_source = {'attendance': Decimal('0'), 'approved_leave': Decimal('0')}

    for leave_date in sorted(set(approved_by_date) | set(attendance_by_date)):
        if leave_date > last_day:
            continue
        attendance_status = attendance_by_date.get(leave_date)
        approved_leave = approved_by_date.get(leave_date)
        if attendance_status == 'Present':
            continue
        if attendance_status == 'Absent':
            units, source = Decimal('1'), 'attendance'
        elif attendance_status == 'Leave':
            units = (
                Decimal('0.5')
                if approved_leave and approved_leave['leave_type'] == 'HalfDay'
                else Decimal('1')
            )
            source = 'attendance'
        elif approved_leave:
            units = Decimal('0.5') if approved_leave['leave_type'] == 'HalfDay' else Decimal('1')
            source = 'approved_leave'
        else:
            continue

        available = max(Decimal('0'), Decimal(allowance_days) - used_days)
        excess = max(Decimal('0'), units - available)
        used_days += units
        if first_day <= leave_date <= last_day:
            month_used += units
            month_excess_by_source[source] += excess
            excess_classes_by_source[source] += (
                Decimal(class_count_by_date.get(leave_date, 0)) * excess
            )

    daily_rate = salary / Decimal(working_days_per_month)

    def calculate_source_deduction(source):
        excess_days = month_excess_by_source[source]
        if deduction_basis == 'PerClass':
            if not scheduled_classes:
                return Decimal('0')
            return salary * excess_classes_by_source[source] / Decimal(scheduled_classes)
        if deduction_basis == 'PerHalfDay':
            return (excess_days * 2) * (daily_rate / 2)
        return excess_days * daily_rate

    attendance_deduction = calculate_source_deduction('attendance').quantize(
        Decimal('0.01'), rounding=ROUND_HALF_UP
    )
    approved_leave_deduction = calculate_source_deduction('approved_leave').quantize(
        Decimal('0.01'), rounding=ROUND_HALF_UP
    )
    deduction = attendance_deduction + approved_leave_deduction
    month_excess = sum(month_excess_by_source.values())
    excess_classes = sum(excess_classes_by_source.values())
    return {
        'leave_used_days': month_used,
        'year_to_date_leave_days': used_days,
        'excess_leave_days': month_excess,
        'classes_missed': excess_classes,
        'scheduled_classes': scheduled_classes,
        'attendance_present_days': attendance_counts['Present'],
        'attendance_absent_days': attendance_counts['Absent'],
        'attendance_late_days': attendance_counts['Late'],
        'attendance_leave_days': attendance_counts['Leave'],
        'excess_attendance_days': month_excess_by_source['attendance'],
        'excess_approved_leave_days': month_excess_by_source['approved_leave'],
        'attendance_deduction_amount': attendance_deduction,
        'approved_leave_deduction_amount': approved_leave_deduction,
        'deduction_amount': deduction,
        'net_salary': max(Decimal('0'), salary - deduction).quantize(
            Decimal('0.01'), rounding=ROUND_HALF_UP
        ),
    }


@finance_bp.route('/dashboard')
@login_required(['Finance'])
def dashboard():
    school_id = session['school_id']
    month_year = date.today().strftime('%Y-%m')
    teachers = query(
        "SELECT COUNT(*) AS count FROM teachers WHERE school_id = %s",
        (school_id,),
        fetch_one=True
    ) or {}
    salary_total = query(
        """SELECT COALESCE(SUM(monthly_salary), 0) AS total
           FROM teacher_payroll_profiles WHERE school_id = %s""",
        (school_id,),
        fetch_one=True
    ) or {}
    pending_leaves = query(
        """SELECT COUNT(*) AS count FROM teacher_leave_requests
           WHERE school_id = %s AND status = 'Pending'""",
        (school_id,),
        fetch_one=True
    ) or {}
    unpaid_fees = query(
        """SELECT COUNT(*) AS count FROM students s
           LEFT JOIN student_fees sf ON sf.student_id = s.id AND sf.month_year = %s
           WHERE s.school_id = %s AND s.status = 'Active'
             AND COALESCE(sf.status, 'Unpaid') <> 'Paid'""",
        (month_year, school_id),
        fetch_one=True
    ) or {}
    return render_template(
        'finance/dashboard.html',
        teacher_count=teachers.get('count', 0),
        monthly_salary_total=salary_total.get('total', 0),
        pending_leave_count=pending_leaves.get('count', 0),
        unpaid_fee_count=unpaid_fees.get('count', 0),
        month_year=month_year
    )


@finance_bp.route('/fees')
@login_required(['Finance'])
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
        """SELECT fs.*, g.name AS grade_name FROM fee_structure fs
           JOIN grades g ON fs.grade_id = g.id
           WHERE g.school_id = %s ORDER BY g.name""",
        (school_id,),
        fetch=True
    )
    students = query(
        """SELECT s.*, sec.name AS section_name, g.name AS grade_name,
                  COALESCE(fs.amount, 0) AS fee_amount,
                  COALESCE(sf.status, 'Unpaid') AS fee_status,
                  sf.month_year, sf.marked_at
           FROM students s
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id AND g.school_id = s.school_id
           LEFT JOIN fee_structure fs ON fs.grade_id = g.id
           LEFT JOIN student_fees sf ON sf.student_id = s.id AND sf.month_year IN (%s, %s)
           WHERE s.school_id = %s AND s.status = 'Active'""",
        (month_key, raw_month, school_id),
        fetch=True
    ) or []

    if grade_id:
        grade_section_ids = [row['id'] for row in query(
            """SELECT sec.id FROM sections sec JOIN grades g ON g.id = sec.grade_id
               WHERE sec.grade_id = %s AND g.school_id = %s""",
            (grade_id, school_id), fetch=True
        )]
        students = [
            student for student in students
            if student.get('section_id') in grade_section_ids
        ]
    if section_id:
        students = [student for student in students if student.get('section_id') == section_id]

    total_collected = sum(
        float(student.get('fee_amount') or 0)
        for student in students
        if (student.get('fee_status') or '').lower() == 'paid'
    )
    paid_count = sum(1 for student in students if (student.get('fee_status') or '').lower() == 'paid')
    return render_template(
        'finance/fees.html',
        grades=grades,
        sections=sections,
        fee_structure=fee_structure,
        students=students,
        selected_month=raw_month,
        grade_id=grade_id,
        section_id=section_id,
        total_collected=total_collected,
        paid_count=paid_count,
        pending_count=len(students) - paid_count
    )


@finance_bp.route('/fees/mark-paid', methods=['POST'])
@login_required(['Finance'])
def mark_fee_paid():
    school_id = session['school_id']
    student_id = request.form.get('student_id', type=int)
    month_year_input = request.form.get('month_year')
    if not student_id or not month_year_input:
        flash('Student and month are required.', 'danger')
        return redirect(url_for('finance.fees'))
    month_key = normalize_month_key(month_year_input)
    student = query(
        "SELECT id, name, user_id FROM students WHERE id = %s AND school_id = %s",
        (student_id, school_id),
        fetch_one=True
    )
    if not student:
        flash('Student not found.', 'danger')
        return redirect(url_for('finance.fees'))
    if not transaction([(
        """INSERT INTO student_fees
           (student_id, month_year, status, marked_by_user_id, marked_at)
           VALUES (%s, %s, 'Paid', %s, NOW())
           ON DUPLICATE KEY UPDATE status = 'Paid',
               marked_by_user_id = VALUES(marked_by_user_id), marked_at = NOW()""",
        (student_id, month_key, session['user_id'])
    )]):
        flash('Fee status could not be saved.', 'danger')
        return redirect(url_for('finance.fees', month=month_year_input))
    if student.get('user_id'):
        _notify_school_user(
            student['user_id'], f'Your fee for {month_year_input} is marked as paid',
            'success', url_for('student.fees'), school_id
        )
    log_activity(session['user_id'], 'STUDENT_FEE_MARKED_PAID',
                 f'Marked student {student_id} fee paid for {month_key}', school_id=school_id)
    flash('Fee status updated.', 'success')
    return redirect(url_for('finance.fees', month=month_year_input))


@finance_bp.route('/fees/set-structure', methods=['POST'])
@login_required(['Finance'])
def set_fee_structure():
    school_id = session['school_id']
    grade_id = request.form.get('grade_id', type=int)
    try:
        amount = _decimal(request.form.get('amount'))
    except ValueError as error:
        flash(str(error), 'danger')
        return redirect(url_for('finance.fees'))
    if not grade_id:
        flash('Grade is required.', 'danger')
        return redirect(url_for('finance.fees'))
    grade = query(
        "SELECT id FROM grades WHERE id = %s AND school_id = %s",
        (grade_id, school_id),
        fetch_one=True
    )
    if not grade:
        flash('Grade not found in this school.', 'danger')
        return redirect(url_for('finance.fees'))
    if not transaction([(
        """INSERT INTO fee_structure (grade_id, amount, created_by)
           VALUES (%s, %s, %s)
           ON DUPLICATE KEY UPDATE amount = VALUES(amount)""",
        (grade_id, amount, session.get('user_id'))
    )]):
        flash('Fee structure could not be saved.', 'danger')
        return redirect(url_for('finance.fees'))
    log_activity(session['user_id'], 'FEE_STRUCTURE_UPDATED',
                 f'Updated fee structure for grade {grade_id}', school_id=school_id)
    flash('Fee structure updated.', 'success')
    return redirect(url_for('finance.fees'))


def _load_payroll_context(school_id, month_year):
    first_day, last_day = _period_dates(month_year)
    teachers = query(
        """SELECT t.id, t.name, t.subject, t.phone, t.email,
                  p.id AS payroll_profile_id,
                  p.employment_type, p.monthly_salary, p.annual_leave_days,
                  p.deduction_basis, p.working_days_per_month
           FROM teachers t
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           LEFT JOIN teacher_payroll_profiles p
                  ON p.teacher_id = t.id AND p.school_id = t.school_id
           WHERE t.school_id = %s AND u.is_active = 1
           ORDER BY t.name""",
        (school_id,),
        fetch=True
    ) or []
    leave_policy = None
    if any(teacher.get('annual_leave_days') is None for teacher in teachers):
        leave_policy = load_school_leave_policy(school_id, query_fn=query)
    leave_rows = query(
        """SELECT teacher_id, leave_date, leave_type
           FROM teacher_leave_requests
           WHERE school_id = %s AND status = 'Approved'
             AND leave_date >= %s AND leave_date <= %s
           ORDER BY teacher_id, leave_date, id""",
        (school_id, date(first_day.year, 1, 1), last_day),
        fetch=True
    ) or []
    attendance_rows = query(
        """SELECT ta.teacher_id, ta.date, ta.status
           FROM teacher_attendance ta
           JOIN teachers t ON t.id = ta.teacher_id
           WHERE t.school_id = %s AND ta.date >= %s AND ta.date <= %s
           ORDER BY ta.teacher_id, ta.date""",
        (school_id, date(first_day.year, 1, 1), last_day),
        fetch=True
    ) or []
    class_rows = query(
        """SELECT tt.teacher_id, tt.day, COUNT(*) AS class_count
           FROM timetable tt
           JOIN teachers t ON t.id = tt.teacher_id
           JOIN sections sec ON sec.id = tt.section_id
           JOIN grades g ON g.id = sec.grade_id
           WHERE t.school_id = %s AND g.school_id = %s
           GROUP BY tt.teacher_id, tt.day""",
        (school_id, school_id),
        fetch=True
    ) or []

    leaves_by_teacher = {}
    for leave in leave_rows:
        leaves_by_teacher.setdefault(leave['teacher_id'], []).append(leave)
    attendance_by_teacher = {}
    for attendance in attendance_rows:
        attendance_by_teacher.setdefault(attendance['teacher_id'], []).append(attendance)
    weekday_names = ('Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday')
    classes_by_teacher = {}
    for row in class_rows:
        day_index = weekday_names.index(row['day'])
        classes_by_teacher.setdefault(row['teacher_id'], {})[day_index] = int(row['class_count'])

    payroll_rows = []
    for teacher in teachers:
        employment_type = teacher.get('employment_type') or 'Permanent'
        annual_allowance = teacher.get('annual_leave_days')
        if annual_allowance is None:
            policy_key = (
                'contract_teacher_annual_days'
                if employment_type == 'Contract'
                else 'permanent_teacher_annual_days'
            )
            annual_allowance = leave_policy[policy_key]
        deduction_basis = teacher.get('deduction_basis') or 'PerDay'
        working_days = int(teacher.get('working_days_per_month') or 22)
        salary = _decimal(teacher.get('monthly_salary'))
        calculation = calculate_leave_deduction(
            leaves_by_teacher.get(teacher['id'], []),
            int(annual_allowance),
            deduction_basis,
            salary,
            working_days,
            classes_by_teacher.get(teacher['id'], {}),
            first_day,
            last_day,
            attendance_by_teacher.get(teacher['id'], [])
        )
        payroll_rows.append({
            **teacher,
            'employment_type': employment_type,
            'monthly_salary': salary,
            'annual_leave_days': int(annual_allowance),
            'deduction_basis': deduction_basis,
            'working_days_per_month': working_days,
            **calculation,
        })
    return first_day, last_day, payroll_rows


@finance_bp.route('/payroll')
@login_required(['Finance'])
def payroll():
    school_id = session['school_id']
    month_year = request.args.get('month') or date.today().strftime('%Y-%m')
    try:
        _period_dates(month_year)
    except ValueError:
        flash('Choose a valid payroll month.', 'warning')
        return redirect(url_for('finance.payroll'))

    _, _, payroll_rows = _load_payroll_context(school_id, month_year)
    saved_run = query(
        "SELECT id, created_at FROM payroll_runs WHERE school_id = %s AND month_year = %s",
        (school_id, month_year),
        fetch_one=True
    )
    saved_items = []
    if saved_run:
        saved_items = query(
            """SELECT pi.*, t.name AS teacher_name
               FROM payroll_items pi JOIN teachers t ON t.id = pi.teacher_id
               WHERE pi.payroll_run_id = %s AND t.school_id = %s
               ORDER BY t.name""",
            (saved_run['id'], school_id),
            fetch=True
        ) or []
    return render_template(
        'finance/payroll.html',
        month_year=month_year,
        payroll_rows=payroll_rows,
        saved_run=saved_run,
        saved_items=saved_items,
        deduction_labels={
            'PerDay': 'Per day',
            'PerHalfDay': 'Per half day',
            'PerClass': 'Per class',
        }
    )


@finance_bp.route('/payroll/slip/<int:teacher_id>/<month_year>')
@login_required(['Finance'])
def salary_slip(teacher_id, month_year):
    school_id = session['school_id']
    try:
        _period_dates(month_year)
    except ValueError:
        abort(404)
    payroll_item = query(
        """SELECT pi.*, t.name AS teacher_name, pr.month_year, pr.created_at
           FROM payroll_items pi
           JOIN payroll_runs pr ON pr.id = pi.payroll_run_id
           JOIN teachers t ON t.id = pi.teacher_id AND t.school_id = pr.school_id
           WHERE pi.teacher_id = %s AND pr.school_id = %s AND pr.month_year = %s""",
        (teacher_id, school_id, month_year),
        fetch_one=True
    )
    if not payroll_item:
        abort(404)
    return render_template(
        'finance/salary_slip.html',
        payroll_item=payroll_item,
        is_teacher_view=False,
        deduction_labels={
            'PerDay': 'Per day',
            'PerHalfDay': 'Per half day',
            'PerClass': 'Per class',
        }
    )


@finance_bp.route('/teachers/<int:teacher_id>/payroll-settings', methods=['POST'])
@login_required(['Finance'])
def save_payroll_settings(teacher_id):
    school_id = session['school_id']
    teacher = query(
        "SELECT id FROM teachers WHERE id = %s AND school_id = %s",
        (teacher_id, school_id),
        fetch_one=True
    )
    if not teacher:
        abort(404)

    employment_type = request.form.get('employment_type')
    deduction_basis = request.form.get('deduction_basis')
    annual_leave_days = request.form.get('annual_leave_days', type=int)
    working_days = request.form.get('working_days_per_month', type=int)
    try:
        salary = _decimal(request.form.get('monthly_salary'))
    except ValueError as error:
        flash(str(error), 'danger')
        return redirect(url_for('finance.payroll'))
    if employment_type not in DEFAULT_LEAVE_DAYS:
        flash('Choose Permanent or Contract employment.', 'danger')
        return redirect(url_for('finance.payroll'))
    if deduction_basis not in DEDUCTION_BASES:
        flash('Choose a valid leave deduction method.', 'danger')
        return redirect(url_for('finance.payroll'))
    if annual_leave_days is None or not 0 <= annual_leave_days <= 366:
        flash('Annual leave must be between 0 and 366 days.', 'danger')
        return redirect(url_for('finance.payroll'))
    if working_days is None or not 1 <= working_days <= 31:
        flash('Working days per month must be between 1 and 31.', 'danger')
        return redirect(url_for('finance.payroll'))

    saved = transaction([(
        """INSERT INTO teacher_payroll_profiles
           (school_id, teacher_id, employment_type, monthly_salary,
            annual_leave_days, deduction_basis, working_days_per_month, updated_by)
           VALUES (%s, %s, %s, %s, %s, %s, %s, %s)
           ON DUPLICATE KEY UPDATE employment_type = VALUES(employment_type),
               monthly_salary = VALUES(monthly_salary),
               annual_leave_days = VALUES(annual_leave_days),
               deduction_basis = VALUES(deduction_basis),
               working_days_per_month = VALUES(working_days_per_month),
               updated_by = VALUES(updated_by)""",
        (
            school_id, teacher_id, employment_type, salary, annual_leave_days,
            deduction_basis, working_days, session['user_id']
        )
    )])
    if not saved:
        flash('Teacher payroll settings could not be saved.', 'danger')
        return redirect(url_for('finance.payroll'))
    log_activity(session['user_id'], 'TEACHER_PAYROLL_PROFILE_UPDATED',
                 f'Updated payroll settings for teacher {teacher_id}', school_id=school_id)
    flash('Teacher payroll settings saved.', 'success')
    return redirect(url_for('finance.payroll'))


@finance_bp.route('/payroll/run', methods=['POST'])
@login_required(['Finance'])
def run_payroll():
    school_id = session['school_id']
    month_year = request.form.get('month_year', '')
    try:
        _period_dates(month_year)
    except ValueError:
        flash('Choose a valid payroll month.', 'danger')
        return redirect(url_for('finance.payroll'))

    existing = query(
        "SELECT id FROM payroll_runs WHERE school_id = %s AND month_year = %s",
        (school_id, month_year),
        fetch_one=True
    )
    if existing:
        flash('Payroll has already been finalized for this month.', 'warning')
        return redirect(url_for('finance.payroll', month=month_year))
    _, _, payroll_rows = _load_payroll_context(school_id, month_year)
    if not payroll_rows or any(
        not row.get('payroll_profile_id') or row['monthly_salary'] <= 0
        for row in payroll_rows
    ):
        flash('Set a positive monthly salary for every active teacher before finalizing payroll.', 'danger')
        return redirect(url_for('finance.payroll', month=month_year))

    writes = [(
        """INSERT INTO payroll_runs (school_id, month_year, created_by)
           VALUES (%s, %s, %s)""",
        (school_id, month_year, session['user_id'])
    )]
    writes.extend((
        """INSERT INTO payroll_items
           (payroll_run_id, teacher_id, employment_type, monthly_salary,
            annual_leave_days, leave_used_days, excess_leave_days, classes_missed,
            deduction_basis, deduction_amount, net_salary,
            attendance_present_days, attendance_absent_days, attendance_late_days,
            attendance_leave_days, excess_attendance_days, excess_approved_leave_days,
            attendance_deduction_amount, approved_leave_deduction_amount)
           VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)""",
        lambda run_id, row=row: (
            run_id, row['id'], row['employment_type'], row['monthly_salary'],
            row['annual_leave_days'], row['year_to_date_leave_days'],
            row['excess_leave_days'], row['classes_missed'], row['deduction_basis'],
            row['deduction_amount'], row['net_salary'],
            row['attendance_present_days'], row['attendance_absent_days'],
            row['attendance_late_days'], row['attendance_leave_days'],
            row['excess_attendance_days'], row['excess_approved_leave_days'],
            row['attendance_deduction_amount'], row['approved_leave_deduction_amount']
        )
    ) for row in payroll_rows)
    run_id = transaction_with_insert_id(writes, require_affected_rows=True)
    if not run_id:
        flash('Payroll could not be finalized. Check the application log for database errors.', 'danger')
        return redirect(url_for('finance.payroll', month=month_year))
    log_activity(session['user_id'], 'MONTHLY_PAYROLL_FINALIZED',
                 f'Finalized payroll for {month_year}', school_id=school_id)
    flash('Payroll finalized and saved as an immutable monthly snapshot.', 'success')
    return redirect(url_for('finance.payroll', month=month_year))


@finance_bp.route('/teacher-leaves')
@login_required(['Finance'])
def teacher_leave_requests():
    school_id = session['school_id']
    requests = query(
        """SELECT lr.*, t.name AS teacher_name
           FROM teacher_leave_requests lr
           JOIN teachers t ON t.id = lr.teacher_id AND t.school_id = lr.school_id
           WHERE lr.school_id = %s
           ORDER BY (lr.status = 'Pending') DESC, lr.leave_date DESC""",
        (school_id,),
        fetch=True
    ) or []
    return render_template('finance/teacher_leave_requests.html', requests=requests)


@finance_bp.route('/teacher-leaves/<int:leave_id>/review', methods=['POST'])
@login_required(['Finance'])
def review_teacher_leave(leave_id):
    school_id = session['school_id']
    action = request.form.get('action')
    review_note = request.form.get('review_note', '').strip()
    if action not in {'approve', 'reject'}:
        abort(400)
    leave = query(
        """SELECT lr.id, lr.teacher_id, lr.leave_date, u.id AS user_id
           FROM teacher_leave_requests lr
           JOIN teachers t ON t.id = lr.teacher_id AND t.school_id = lr.school_id
           JOIN users u ON u.id = t.user_id AND u.school_id = t.school_id
           WHERE lr.id = %s AND lr.school_id = %s AND lr.status = 'Pending'""",
        (leave_id, school_id),
        fetch_one=True
    )
    if not leave:
        flash('This teacher leave request is no longer pending.', 'warning')
        return redirect(url_for('finance.teacher_leave_requests'))

    status = 'Approved' if action == 'approve' else 'Rejected'
    updated = transaction([(
        """UPDATE teacher_leave_requests
           SET status = %s, reviewed_by = %s, reviewed_at = NOW(), review_note = %s
           WHERE id = %s AND school_id = %s AND status = 'Pending'""",
        (status, session['user_id'], review_note or None, leave_id, school_id)
    )], require_affected_rows=True)
    if not updated:
        flash('Teacher leave request could not be updated.', 'danger')
        return redirect(url_for('finance.teacher_leave_requests'))
    _notify_school_user(
        leave['user_id'],
        f'Your leave request for {leave["leave_date"]} has been {status.lower()}.',
        'success' if status == 'Approved' else 'warning',
        url_for('teacher.my_leave'),
        school_id
    )
    log_activity(session['user_id'], 'TEACHER_LEAVE_REVIEWED',
                 f'{status} teacher leave request {leave_id}', school_id=school_id)
    flash(f'Teacher leave request {status.lower()}.', 'success')
    return redirect(url_for('finance.teacher_leave_requests'))


@finance_bp.route('/teacher-leave/<int:leave_id>/delete', methods=['POST'])
@login_required(['Finance'])
def delete_teacher_leave(leave_id):
    school_id = session['school_id']
    deleted = transaction([(
        """DELETE FROM teacher_leave_requests
           WHERE id = %s AND school_id = %s AND status = 'Pending'""",
        (leave_id, school_id)
    )], require_affected_rows=True)
    if not deleted:
        flash('Pending leave request could not be removed.', 'danger')
    else:
        log_activity(session['user_id'], 'TEACHER_LEAVE_REQUEST_DELETED',
                     f'Deleted pending teacher leave request {leave_id}', school_id=school_id)
        flash('Pending leave request removed.', 'success')
    return redirect(url_for('finance.teacher_leave_requests'))
