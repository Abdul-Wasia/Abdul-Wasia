"""Printable documents and quick-alert modules for SchoolSync.

This module is purely additive. It reuses the existing database tables,
session context and authentication helpers without touching existing routes.

Contents:
    * Printable monthly fee challan (browser print / save as PDF)
    * Printable student academic report card
    * Defaulters & fee summary report (Finance / Principal panel)
    * WhatsApp quick-alert link builder used by the templates
"""

import re
import logging
import os
import secrets
import csv
import io
from concurrent.futures import ThreadPoolExecutor
from calendar import monthrange
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from pathlib import Path
from urllib.parse import quote

import requests
from flask import Blueprint, abort, current_app, request, session, flash, redirect, url_for, send_file
from utils.mobile_responses import render_template

from database.connection import query, normalize_month_key, transaction
from routes.auth_routes import login_required, log_activity
from security.file_uploads import UploadValidationError, save_validated_upload
from config import Config
from routes.academic_helpers import (
    CLASS_11_12_STREAMS,
    SSC_STREAMS,
    KG_TO_8_STREAM,
    INTERNAL_EXAM_TYPES,
    grade_level_from_name,
    evaluate_percentage,
)

logger = logging.getLogger(__name__)

# ---------------------------------------------------------------------------
# Tunable policy values (used for the challan). These are display-only and do
# not require any database change.
# ---------------------------------------------------------------------------
FEE_DUE_DAY = 10            # Day of the month the fee is due
LATE_FEE_FLAT = 200.0       # Flat late-fee fine applied after the due date
PASS_MARK_PERCENTAGE = 40.0  # Minimum percentage to pass a subject / overall

STAFF_ROLES = {'IT_Admin', 'FA', 'Finance', 'Principal'}
DOCUMENT_STAFF_ROLES = {'IT_Admin', 'FA', 'Principal'}
FEE_STAFF_ROLES = {'IT_Admin', 'FA', 'Finance', 'Principal'}
STUDENT_PAGE_SIZE = 25
MAX_FEE_REMINDER_RECIPIENTS = 25
PREVIOUS_RECORD_TYPES = {'Subject', 'Assignment', 'Result', 'Attendance', 'Note', 'Other'}

documents_bp = Blueprint('documents', __name__)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def build_whatsapp_link(phone, message=''):
    """Return a wa.me click-to-chat URL for a parent contact number.

    Local Pakistani numbers such as ``03001234567`` are normalised to the
    international ``923001234567`` form expected by WhatsApp.
    """
    digits = re.sub(r'\D', '', phone or '')
    if not digits:
        return ''
    if digits.startswith('00'):
        digits = digits[2:]
    if digits.startswith('0'):
        digits = '92' + digits[1:]
    elif not digits.startswith('92') and len(digits) <= 10:
        digits = '92' + digits
    link = 'https://wa.me/' + digits
    if message:
        link += '?text=' + quote(message)
    return link


def _grade_for(percentage):
    """Map a percentage to a letter grade."""
    if percentage is None:
        return '-'
    if percentage >= 90:
        return 'A+'
    if percentage >= 80:
        return 'A'
    if percentage >= 70:
        return 'B'
    if percentage >= 60:
        return 'C'
    if percentage >= 50:
        return 'D'
    return 'F'


def _safe_percentage(obtained, total):
    try:
        obtained = float(obtained or 0)
        total = float(total or 0)
    except (TypeError, ValueError):
        return 0.0
    if total <= 0:
        return 0.0
    return round(obtained / total * 100, 1)


def _load_student(student_id):
    return query(
        """SELECT s.*, sec.name AS section_name, sec.grade_id AS grade_id,
                  g.name AS grade_name, school.name AS school_name,
                  school.address AS school_address
           FROM students s
           LEFT JOIN sections sec
             ON s.section_id = sec.id
            AND EXISTS (
                SELECT 1 FROM grades section_grade
                WHERE section_grade.id = sec.grade_id
                  AND section_grade.school_id = s.school_id
            )
           LEFT JOIN grades g
             ON sec.grade_id = g.id
            AND g.school_id = s.school_id
           JOIN schools school ON school.id = s.school_id
           WHERE s.id = %s AND s.school_id = %s""",
        (student_id, session.get('school_id')),
        fetch_one=True
    )


def _can_view_student(student):
    user_type = session.get('user_type')
    if user_type in STAFF_ROLES or user_type == 'Teacher':
        return True
    if user_type == 'Student':
        own = query(
            "SELECT id FROM students WHERE user_id = %s AND school_id = %s",
            (session.get('user_id'), session.get('school_id')),
            fetch_one=True
        )
        return bool(own and own['id'] == student['id'])
    return False


def _previous_record_upload_path(file_path):
    prefix = 'private/previous_academic_records/'
    if not file_path or not file_path.startswith(prefix):
        return None
    filename = file_path[len(prefix):]
    if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
        return None
    root = Path(current_app.config.get(
        'PRIVATE_DOCUMENTS_FOLDER',
        os.path.join(current_app.instance_path, 'student_documents')
    )).resolve()
    candidate = (root / 'previous_academic_records' / filename).resolve()
    try:
        candidate.relative_to(root)
    except ValueError:
        return None
    return candidate if candidate.is_file() else None


def _grade_ids_for_level(school_id, class_level):
    grades = query(
        "SELECT id, name FROM grades WHERE school_id = %s ORDER BY id",
        (school_id,),
        fetch=True
    ) or []
    return [
        grade['id'] for grade in grades
        if grade_level_from_name(grade.get('name')) == int(class_level)
    ]


def _normalize_whatsapp_phone(phone):
    """Normalize a stored parent phone to the international digits-only format."""
    digits = re.sub(r'\D', '', phone or '')
    if digits.startswith('00'):
        digits = digits[2:]
    if digits.startswith('0'):
        digits = '92' + digits[1:]
    elif not digits.startswith('92') and len(digits) <= 10:
        digits = '92' + digits
    if not re.fullmatch(r'[1-9]\d{7,14}', digits):
        return ''
    return digits


def _whatsapp_api_ready():
    config = current_app.config
    return bool(
        config.get('WHATSAPP_ACCESS_TOKEN')
        and re.fullmatch(r'\d+', config.get('WHATSAPP_PHONE_NUMBER_ID', ''))
        and re.fullmatch(r'v\d+\.\d+', config.get('WHATSAPP_GRAPH_API_VERSION', ''))
        and re.fullmatch(r'[a-z0-9_]{1,128}', config.get('WHATSAPP_FEE_TEMPLATE', ''))
        and re.fullmatch(r'[a-z]{2}(?:_[A-Z]{2})?', config.get('WHATSAPP_TEMPLATE_LANGUAGE', ''))
    )


def _send_fee_template(phone, student_name, month, amount, school_name, api_config):
    """Send one approved fee utility template through Meta's WhatsApp Cloud API."""
    config = api_config
    url = (
        f"https://graph.facebook.com/{config['WHATSAPP_GRAPH_API_VERSION']}/"
        f"{config['WHATSAPP_PHONE_NUMBER_ID']}/messages"
    )
    payload = {
        'messaging_product': 'whatsapp',
        'recipient_type': 'individual',
        'to': phone,
        'type': 'template',
        'template': {
            'name': config['WHATSAPP_FEE_TEMPLATE'],
            'language': {'code': config['WHATSAPP_TEMPLATE_LANGUAGE']},
            'components': [{
                'type': 'body',
                'parameters': [
                    {'type': 'text', 'text': student_name},
                    {'type': 'text', 'text': month},
                    {'type': 'text', 'text': str(amount)},
                    {'type': 'text', 'text': school_name},
                ],
            }],
        },
    }
    try:
        response = requests.post(
            url,
            headers={'Authorization': f"Bearer {config['WHATSAPP_ACCESS_TOKEN']}"},
            json=payload,
            timeout=(3, 8),
        )
    except requests.RequestException as error:
        logger.warning("WhatsApp fee reminder request failed (%s)", type(error).__name__)
        return False, None, 'network_error'

    try:
        data = response.json()
    except ValueError:
        data = {}
    if not isinstance(data, dict):
        data = {}

    if response.ok:
        messages = data.get('messages') or []
        message_id = messages[0].get('id') if messages and isinstance(messages[0], dict) else None
        if message_id:
            return True, message_id, None
        return False, None, 'invalid_provider_response'

    error = data.get('error') or {}
    error_code = str(error.get('code') or response.status_code)[:80]
    logger.warning("WhatsApp fee reminder rejected (HTTP %s, code %s)", response.status_code, error_code)
    return False, None, error_code


def _resolve_month(raw_month):
    """Return (display_month, month_key, due_date) for a requested month."""
    raw_month = (raw_month or '').strip()
    if not raw_month:
        raw_month = date.today().strftime('%b %Y')
    month_key = normalize_month_key(raw_month)
    try:
        year = int(month_key[:4])
        month = int(month_key[5:7])
    except (ValueError, IndexError):
        today = date.today()
        year, month = today.year, today.month
        month_key = today.strftime('%Y-%m')
    last_day = monthrange(year, month)[1]
    due_day = min(FEE_DUE_DAY, last_day)
    due_date = date(year, month, due_day)
    display_month = date(year, month, 1).strftime('%b %Y')
    return display_month, month_key, due_date


def _lookup_fee_amount(grade_id, month_key):
    """Return the monthly fee amount for a grade, tolerating both schemas."""
    if not grade_id:
        return 0.0
    if Config.DB_BACKEND == 'mysql' and query("SHOW COLUMNS FROM fee_structure LIKE 'month_year'", fetch_one=True):
        monthly = query('SELECT amount FROM fee_structure WHERE grade_id=%s AND month_year=%s LIMIT 1',
                        (grade_id, month_key), fetch_one=True)
        if monthly and monthly.get('amount') is not None:
            return float(monthly['amount'])
    row = query(
        "SELECT amount FROM fee_structure WHERE grade_id = %s ORDER BY id DESC LIMIT 1",
        (grade_id,),
        fetch_one=True
    )
    try:
        return float(row['amount']) if row and row.get('amount') is not None else 0.0
    except (TypeError, ValueError):
        return 0.0


def _fee_status(student_id, month_key, raw_month):
    row = query(
        """SELECT status FROM student_fees
           WHERE student_id = %s AND month_year IN (%s, %s)
           ORDER BY id DESC LIMIT 1""",
        (student_id, month_key, raw_month),
        fetch_one=True
    )
    status = (row or {}).get('status') or 'Unpaid'
    return status


def _fee_roster_sql(school_id, month_key, raw_month, grade_id=None, section_id=None):
    sql = """SELECT s.id, s.name, s.student_system_id, s.roll_number,
                    s.parent_contact, s.father_name, s.school_id,
                    sec.name AS section_name, sec.grade_id AS grade_id,
                    g.name AS grade_name, school.name AS school_name,
                    COALESCE(fs.amount, 0) AS fee_amount,
                    COALESCE((
                        SELECT fee.status FROM student_fees fee
                        WHERE fee.student_id = s.id
                          AND fee.month_year IN (%s, %s)
                        ORDER BY fee.id DESC LIMIT 1
                    ), 'Unpaid') AS fee_status,
                    consent.consent_status AS whatsapp_consent_status,
                    consent.consent_source AS whatsapp_consent_source,
                    reminder.status AS reminder_status,
                    reminder.error_code AS reminder_error_code
             FROM students s
             JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
             JOIN schools school ON school.id = s.school_id
             LEFT JOIN sections sec
                    ON s.section_id = sec.id
                   AND EXISTS (
                       SELECT 1 FROM grades section_grade
                       WHERE section_grade.id = sec.grade_id
                         AND section_grade.school_id = s.school_id
                   )
             LEFT JOIN grades g ON sec.grade_id = g.id AND g.school_id = s.school_id
             LEFT JOIN (
                 SELECT grade_id, MAX(amount) AS amount
                 FROM fee_structure GROUP BY grade_id
             ) fs ON fs.grade_id = g.id
             LEFT JOIN parent_whatsapp_consents consent
                    ON consent.school_id = s.school_id
                   AND consent.student_id = s.id
                   AND consent.parent_phone = s.parent_contact
             LEFT JOIN whatsapp_fee_reminders reminder
                    ON reminder.school_id = s.school_id
                   AND reminder.student_id = s.id
                   AND reminder.month_year = %s
             WHERE s.school_id = %s AND u.school_id = %s
               AND s.status = 'Active'"""
    params = [month_key, raw_month, month_key, school_id, school_id]
    if grade_id:
        sql += " AND g.id = %s"
        params.append(grade_id)
    if section_id:
        sql += " AND s.section_id = %s"
        params.append(section_id)
    return sql, params


# ---------------------------------------------------------------------------
# 1. Printable Fee Challan
# ---------------------------------------------------------------------------
@documents_bp.route('/fee-challan/<int:student_id>')
@login_required(['IT_Admin', 'Finance', 'Principal', 'Student'])
def fee_challan(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)

    raw_month = request.args.get('month', '')
    display_month, month_key, due_date = _resolve_month(raw_month)

    total_fee = _lookup_fee_amount(student.get('grade_id'), month_key)
    status = _fee_status(student_id, month_key, display_month)
    is_paid = status.lower() == 'paid'

    late_fee = 0.0
    if not is_paid and date.today() > due_date:
        late_fee = LATE_FEE_FLAT
    payable = total_fee + late_fee

    return render_template(
        'print/fee_challan.html',
        student=student,
        month=display_month,
        month_key=month_key,
        due_date=due_date,
        total_fee=total_fee,
        late_fee=late_fee,
        payable=payable,
        status='Paid' if is_paid else 'Unpaid',
        issued_on=date.today()
    )


# ---------------------------------------------------------------------------
# 2. Report Card / Result Generator
# ---------------------------------------------------------------------------
@documents_bp.route('/report-card/<int:student_id>')
@login_required(['IT_Admin', 'Principal', 'Student'])
def report_card(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)

    exam_type = request.args.get('exam_type')
    params = [student_id]
    sql = """SELECT r.*, sub.subject_name
             FROM results r
             JOIN subjects sub ON r.subject_id = sub.id
             WHERE r.student_id = %s"""
    if exam_type:
        sql += " AND r.exam_type = %s"
        params.append(exam_type)
    sql += " ORDER BY sub.subject_name, r.exam_date"

    rows = query(sql, tuple(params), fetch=True) or []
    board_rows = query(
        """SELECT entries.subject_name, entries.marks_obtained,
                  entries.total_marks, entries.theory_marks, entries.practical_marks,
                  entries.board_grade_gpa, entries.grade_label,
                  batch.academic_session,
                  batch.received_date AS exam_date,
                  'Board' AS exam_type, NULL AS grade,
                  candidate.external_roll_number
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
           ORDER BY batch.received_date, entries.subject_name""",
        (student_id, student['school_id']),
        fetch=True
    ) or []
    rows.extend(board_rows)

    subjects = {}
    for row in rows:
        name = row['subject_name']
        entry = subjects.setdefault(name, {
            'subject_name': name,
            'obtained': 0.0,
            'total': 0.0,
            'exams': []
        })
        entry['obtained'] += float(row.get('marks_obtained') or 0)
        entry['total'] += float(row.get('total_marks') or 0)
        entry['exams'].append(row)

    total_obtained = 0.0
    total_max = 0.0
    subject_rows = []
    grade_level = grade_level_from_name(student.get('grade_name'))
    for name, entry in subjects.items():
        percentage = _safe_percentage(entry['obtained'], entry['total'])
        board_exam_entries = [
            row for row in entry['exams'] if row.get('exam_type') == 'Board'
        ]
        if board_exam_entries and grade_level in {9, 10, 11, 12}:
            external_session = board_exam_entries[0].get('academic_session')
            grade_eval = evaluate_percentage(
                entry['obtained'],
                entry['total'],
                grade_level,
                external_session or board_exam_entries[0].get('exam_date'),
                'External',
            )
            passed = grade_eval['passed']
            entry['grade'] = board_exam_entries[0].get('board_grade_gpa') or grade_eval['grade']
            entry['pass_mark'] = grade_eval['pass_mark']
        else:
            passed = percentage >= PASS_MARK_PERCENTAGE
            entry['grade'] = _grade_for(percentage)
            entry['pass_mark'] = PASS_MARK_PERCENTAGE
        entry['percentage'] = percentage
        entry['passed'] = passed
        sub_entry = dict(entry)
        sub_entry.pop('exams', None)
        subject_rows.append(sub_entry)
        total_obtained += entry['obtained']
        total_max += entry['total']

    subject_rows.sort(key=lambda item: item['subject_name'])
    overall_percentage = _safe_percentage(total_obtained, total_max)
    overall_passed = bool(subject_rows) and all(item['passed'] for item in subject_rows)
    overall_grade = _grade_for(overall_percentage)

    return render_template(
        'print/report_card.html',
        student=student,
        subject_rows=subject_rows,
        total_obtained=round(total_obtained, 2),
        total_max=round(total_max, 2),
        overall_percentage=overall_percentage,
        overall_grade=overall_grade,
        overall_passed=overall_passed,
        exam_type=exam_type,
        issued_on=date.today()
    )


# ---------------------------------------------------------------------------
# 4. Defaulters & Fee Summary Report
# ---------------------------------------------------------------------------
@documents_bp.route('/defaulters')
@login_required(['IT_Admin', 'FA', 'Finance', 'Principal'])
def defaulters():
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    raw_month = request.args.get('month', '')
    display_month, month_key, _ = _resolve_month(raw_month)
    grade_id = request.args.get('grade_id', type=int)
    section_id = request.args.get('section_id', type=int)
    page = max(request.args.get('page', 1, type=int) or 1, 1)
    roster_sql, params = _fee_roster_sql(
        school_id, month_key, display_month, grade_id, section_id
    )
    totals = query(
        """SELECT COUNT(*) AS student_count,
                  COALESCE(SUM(fee_amount), 0) AS total_expected,
                  COALESCE(SUM(CASE WHEN LOWER(fee_status) <> 'paid'
                                    THEN fee_amount ELSE 0 END), 0) AS total_outstanding,
                  SUM(CASE WHEN LOWER(fee_status) <> 'paid' THEN 1 ELSE 0 END) AS defaulter_count
           FROM ({}) fee_roster""".format(roster_sql),
        tuple(params),
        fetch_one=True
    ) or {}
    if isinstance(totals, list):
        totals = totals[0] if totals else {}
    elif not isinstance(totals, dict):
        totals = {}
    total_defaulters = int(totals.get('defaulter_count') or 0)
    total_pages = max((total_defaulters + STUDENT_PAGE_SIZE - 1) // STUDENT_PAGE_SIZE, 1)
    page = min(page, total_pages)
    defaulters = query(
        """SELECT * FROM ({}) fee_roster
           WHERE LOWER(fee_status) <> 'paid'
           ORDER BY grade_name, section_name, roll_number, name
           LIMIT %s OFFSET %s""".format(roster_sql),
        tuple(params + [STUDENT_PAGE_SIZE, (page - 1) * STUDENT_PAGE_SIZE]),
        fetch=True
    ) or []
    for student in defaulters:
        student['whatsapp_phone_valid'] = bool(
            _normalize_whatsapp_phone(student.get('parent_contact'))
        )
    total_expected = float(totals.get('total_expected') or 0)
    total_outstanding = float(totals.get('total_outstanding') or 0)
    total_collected = total_expected - total_outstanding

    grades = query(
        "SELECT * FROM grades WHERE school_id = %s ORDER BY name",
        (school_id,),
        fetch=True
    )
    sections = query(
        """SELECT sec.* FROM sections sec
           JOIN grades g ON g.id = sec.grade_id
           WHERE g.school_id = %s
           ORDER BY sec.name""",
        (school_id,),
        fetch=True
    )

    return render_template(
        'fa/defaulters.html',
        defaulters=defaulters,
        total_outstanding=total_outstanding,
        total_collected=total_collected,
        total_expected=total_expected,
        total_defaulters=total_defaulters,
        page=page,
        total_pages=total_pages,
        selected_month=display_month,
        month_key=month_key,
        grade_id=grade_id,
        section_id=section_id,
        grades=grades,
        sections=sections,
        whatsapp_api_ready=_whatsapp_api_ready(),
    )


@documents_bp.route('/fee-reminders/<int:student_id>/consent', methods=['POST'])
@login_required(['IT_Admin', 'FA', 'Finance', 'Principal'])
def update_whatsapp_consent(student_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    student = query(
        """SELECT id, parent_contact FROM students
           WHERE id = %s AND school_id = %s""",
        (student_id, school_id),
        fetch_one=True
    )
    if not student:
        abort(404)

    status = request.form.get('consent_status', '')
    source = request.form.get('consent_source', '').strip()
    phone = (student.get('parent_contact') or '').strip()
    if status not in {'OptedIn', 'OptedOut'} or not _normalize_whatsapp_phone(phone):
        flash('A valid parent phone number and consent choice are required.', 'danger')
        return redirect(url_for('documents.defaulters'))
    if status == 'OptedIn' and (
        len(source) < 3 or len(source) > 120
        or request.form.get('confirm_consent') != 'yes'
    ):
        flash('Record where the parent’s WhatsApp permission was obtained before opting in.', 'danger')
        return redirect(url_for('documents.defaulters'))

    consent_id = query(
        """INSERT INTO parent_whatsapp_consents
           (school_id, student_id, parent_phone, consent_status, consent_source, recorded_by_user_id)
           VALUES (%s, %s, %s, %s, %s, %s)
           ON DUPLICATE KEY UPDATE id = LAST_INSERT_ID(id),
               consent_status = VALUES(consent_status),
               consent_source = VALUES(consent_source),
               recorded_by_user_id = VALUES(recorded_by_user_id),
               recorded_at = CURRENT_TIMESTAMP""",
        (school_id, student_id, phone, status, source or None, session['user_id'])
    )
    if not consent_id:
        flash('The parent consent record could not be saved.', 'danger')
        return redirect(url_for('documents.defaulters'))
    flash('Parent WhatsApp consent status updated.', 'success')
    return redirect(url_for(
        'documents.defaulters',
        month=request.args.get('month') or request.form.get('month'),
        grade_id=request.args.get('grade_id') or request.form.get('grade_id'),
        section_id=request.args.get('section_id') or request.form.get('section_id'),
        page=request.args.get('page') or request.form.get('page')
    ))


@documents_bp.route('/fee-reminders/send', methods=['POST'])
@login_required(['IT_Admin', 'FA', 'Finance', 'Principal'])
def send_fee_reminders():
    if not _whatsapp_api_ready():
        flash('WhatsApp bulk sending is not configured. Ask the administrator to configure the Meta Cloud API settings.', 'warning')
        return redirect(url_for('documents.defaulters'))
    if request.form.get('confirm_send') != 'yes':
        flash('Review the selected fee reminders and confirm before sending.', 'warning')
        return redirect(url_for('documents.defaulters'))

    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    raw_month = request.form.get('month', '')
    display_month, month_key, _ = _resolve_month(raw_month)
    grade_id = request.form.get('grade_id', type=int)
    section_id = request.form.get('section_id', type=int)
    selected_ids = []
    for raw_id in request.form.getlist('student_ids'):
        try:
            student_id = int(raw_id)
        except (TypeError, ValueError):
            continue
        if student_id > 0 and student_id not in selected_ids:
            selected_ids.append(student_id)
    if not selected_ids or len(selected_ids) > MAX_FEE_REMINDER_RECIPIENTS:
        flash(f'Select between 1 and {MAX_FEE_REMINDER_RECIPIENTS} eligible parents on this page.', 'danger')
        return redirect(url_for(
            'documents.defaulters',
            month=display_month,
            grade_id=grade_id,
            section_id=section_id
        ))

    roster_sql, params = _fee_roster_sql(
        school_id, month_key, display_month, grade_id, section_id
    )
    placeholders = ','.join(['%s'] * len(selected_ids))
    recipients = query(
        """SELECT * FROM ({}) fee_roster
           WHERE id IN ({}) AND LOWER(fee_status) <> 'paid'
             AND whatsapp_consent_status = 'OptedIn'
             AND whatsapp_consent_source IS NOT NULL
             AND COALESCE(reminder_status, '') NOT IN ('Sent', 'Pending')
           ORDER BY id""".format(roster_sql, placeholders),
        tuple(params + selected_ids),
        fetch=True
    ) or []
    if not recipients:
        flash('No selected students are currently eligible: each must be unpaid, have current parent consent, and not already have a sent reminder for this month.', 'warning')
        return redirect(url_for(
            'documents.defaulters',
            month=display_month,
            grade_id=grade_id,
            section_id=section_id
        ))

    sent_count = 0
    failed_count = 0
    skipped_count = len(selected_ids) - len(recipients)
    reserved_recipients = []
    for recipient in recipients:
        phone = _normalize_whatsapp_phone(recipient.get('parent_contact'))
        if not phone:
            skipped_count += 1
            continue

        reminder_id = query(
            """INSERT IGNORE INTO whatsapp_fee_reminders
               (school_id, student_id, month_year, parent_phone, status, sent_by_user_id)
               VALUES (%s, %s, %s, %s, 'Pending', %s)""",
            (school_id, recipient['id'], month_key, recipient['parent_contact'], session['user_id'])
        )
        if not reminder_id:
            previous = query(
                """SELECT id, status FROM whatsapp_fee_reminders
                   WHERE school_id = %s AND student_id = %s AND month_year = %s""",
                (school_id, recipient['id'], month_key),
                fetch_one=True
            )
            if not previous or previous.get('status') != 'Failed':
                skipped_count += 1
                continue
            retry_reserved = transaction(
                [(
                    """UPDATE whatsapp_fee_reminders
                       SET status = 'Pending', error_code = NULL,
                           provider_message_id = NULL, attempt_count = attempt_count + 1,
                           attempted_at = CURRENT_TIMESTAMP, sent_by_user_id = %s
                       WHERE id = %s AND school_id = %s AND status = 'Failed'""",
                    (session['user_id'], previous['id'], school_id)
                )],
                require_affected_rows=True
            )
            if not retry_reserved:
                skipped_count += 1
                continue
            reminder_id = previous['id']

        reserved_recipients.append({
            'recipient': recipient,
            'phone': phone,
            'reminder_id': reminder_id,
        })

    api_config = {
        key: current_app.config[key]
        for key in (
            'WHATSAPP_ACCESS_TOKEN',
            'WHATSAPP_PHONE_NUMBER_ID',
            'WHATSAPP_GRAPH_API_VERSION',
            'WHATSAPP_FEE_TEMPLATE',
            'WHATSAPP_TEMPLATE_LANGUAGE',
        )
    }

    def send_reserved(item):
        recipient = item['recipient']
        return _send_fee_template(
            item['phone'],
            recipient['name'],
            display_month,
            recipient.get('fee_amount') or 0,
            recipient.get('school_name') or 'School',
            api_config,
        )

    with ThreadPoolExecutor(max_workers=5) as executor:
        results = list(executor.map(send_reserved, reserved_recipients))

    for item, result in zip(reserved_recipients, results):
        sent, provider_message_id, error_code = result
        reminder_id = item['reminder_id']
        if sent:
            saved = transaction(
                [(
                    """UPDATE whatsapp_fee_reminders
                       SET status = 'Sent', provider_message_id = %s, error_code = NULL,
                           sent_at = CURRENT_TIMESTAMP
                       WHERE id = %s AND school_id = %s AND status = 'Pending'""",
                    (provider_message_id, reminder_id, school_id),
                )],
                require_affected_rows=True
            )
            if saved:
                sent_count += 1
            else:
                logger.error("WhatsApp accepted a fee reminder but its status could not be saved (reminder id %s)", reminder_id)
                failed_count += 1
        else:
            saved = transaction(
                [(
                    """UPDATE whatsapp_fee_reminders
                       SET status = 'Failed', error_code = %s
                       WHERE id = %s AND school_id = %s AND status = 'Pending'""",
                    (error_code or 'provider_error', reminder_id, school_id),
                )],
                require_affected_rows=True
            )
            failed_count += 1
            if not saved:
                logger.error("Failed WhatsApp fee reminder status could not be saved (reminder id %s)", reminder_id)

    if sent_count:
        flash(f'WhatsApp accepted {sent_count} fee reminder(s).', 'success')
    if failed_count:
        flash(f'{failed_count} reminder(s) could not be sent. Review the error status and Meta template configuration, then retry failed entries.', 'danger')
    if skipped_count:
        flash(f'{skipped_count} selected student(s) were skipped because their status changed, consent was missing, or a reminder was already sent.', 'info')
    return redirect(url_for(
        'documents.defaulters',
        month=display_month,
        grade_id=grade_id,
        section_id=section_id
    ))


# ---------------------------------------------------------------------------
# 5. Documents Center (staff picker for report cards / fee challans)
# ---------------------------------------------------------------------------
EXAM_TYPES = list(INTERNAL_EXAM_TYPES)


@documents_bp.route('/documents')
@login_required(['IT_Admin', 'Principal'])
def index():
    """Staff-facing directory to quickly open documents for any student."""
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    raw_month = request.args.get('month', '')
    display_month, month_key, _ = _resolve_month(raw_month)
    grade_id = request.args.get('grade_id', type=int)
    section_id = request.args.get('section_id', type=int)
    search = request.args.get('search', '').strip()
    exam_type = request.args.get('exam_type', '').strip()
    page = max(request.args.get('page', 1, type=int) or 1, 1)

    where_sql = """ FROM students s
             JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
             LEFT JOIN sections sec ON s.section_id = sec.id
             LEFT JOIN grades g ON sec.grade_id = g.id AND g.school_id = s.school_id
             WHERE s.school_id = %s AND s.status = 'Active'"""
    params = [school_id]

    if grade_id:
        where_sql += " AND g.id = %s"
        params.append(grade_id)
    if section_id:
        where_sql += " AND s.section_id = %s"
        params.append(section_id)
    if search:
        prefix = search.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_') + '%'
        where_sql += """ AND (s.name LIKE %s OR s.student_system_id LIKE %s
                              OR s.roll_number LIKE %s)"""
        params.extend([prefix, prefix, prefix])
    total_students_row = query(
        "SELECT COUNT(*) AS total" + where_sql,
        tuple(params),
        fetch_one=True
    ) or {}
    total_students = int(total_students_row.get('total') or 0)
    total_pages = max((total_students + STUDENT_PAGE_SIZE - 1) // STUDENT_PAGE_SIZE, 1)
    page = min(page, total_pages)
    students = query(
        """SELECT s.id, s.name, s.student_system_id, s.roll_number,
                  s.parent_contact, s.father_name,
                  sec.name AS section_name, g.name AS grade_name
           """ + where_sql + """
           ORDER BY g.name, sec.name, s.roll_number, s.id
           LIMIT %s OFFSET %s""",
        tuple(params + [STUDENT_PAGE_SIZE, (page - 1) * STUDENT_PAGE_SIZE]),
        fetch=True
    ) or []
    grades = query(
        "SELECT * FROM grades WHERE school_id = %s ORDER BY name",
        (school_id,),
        fetch=True
    )
    sections = query(
        """SELECT sec.id, sec.name, sec.grade_id, g.name AS grade_name
           FROM sections sec
           JOIN grades g ON g.id = sec.grade_id
           WHERE g.school_id = %s
           ORDER BY g.name, sec.name""",
        (school_id,),
        fetch=True
    )

    return render_template(
        'documents/index.html',
        students=students,
        grades=grades,
        sections=sections,
        selected_month=display_month,
        month_key=month_key,
        grade_id=grade_id,
        section_id=section_id,
        search=search,
        page=page,
        total_pages=total_pages,
        total_students=total_students,
        exam_type=exam_type,
        exam_types=EXAM_TYPES
    )


@documents_bp.route('/documents/students/<int:student_id>', methods=['GET', 'POST'])
@login_required(['IT_Admin', 'Principal'])
def student_profile(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)

    school_id = student['school_id']
    if request.method == 'POST':
        previous_school = request.form.get('previous_school', '').strip()
        previous_grade = request.form.get('previous_grade', '').strip()
        academic_year = request.form.get('academic_year', '').strip()
        record_type = request.form.get('record_type', '').strip()
        subject_name = request.form.get('subject_name', '').strip()
        title = request.form.get('title', '').strip()
        details = request.form.get('details', '').strip()
        record_date_raw = request.form.get('record_date', '').strip()
        marks_raw = request.form.get('marks_obtained', '').strip()
        total_raw = request.form.get('total_marks', '').strip()

        try:
            record_date = date.fromisoformat(record_date_raw) if record_date_raw else None
            marks_obtained = Decimal(marks_raw) if marks_raw else None
            total_marks = Decimal(total_raw) if total_raw else None
        except (TypeError, ValueError, InvalidOperation):
            flash('Enter a valid record date and numeric marks.', 'danger')
            return redirect(url_for(
                'documents.student_profile',
                student_id=student_id,
                tab='previous-history'
            ))

        if (
            not previous_school or len(previous_school) > 150
            or len(previous_grade) > 80
            or (academic_year and not re.fullmatch(r'\d{4}(?:-\d{2,4})?', academic_year))
            or record_type not in PREVIOUS_RECORD_TYPES
            or len(subject_name) > 150
            or len(title) > 200
            or not title
            or len(details) > 10000
            or (record_type in {'Subject', 'Assignment', 'Result'} and not subject_name)
        ):
            flash('Check the previous school, record type, subject, and required title fields.', 'danger')
            return redirect(url_for(
                'documents.student_profile',
                student_id=student_id,
                tab='previous-history'
            ))

        if (marks_obtained is None) != (total_marks is None):
            flash('Enter both marks obtained and total marks, or leave both blank.', 'danger')
            return redirect(url_for(
                'documents.student_profile',
                student_id=student_id,
                tab='previous-history'
            ))
        if marks_obtained is not None and (
            not marks_obtained.is_finite()
            or not total_marks.is_finite()
            or marks_obtained < 0
            or total_marks <= 0
            or marks_obtained > total_marks
        ):
            flash('Marks must be valid, non-negative, and no greater than the total marks.', 'danger')
            return redirect(url_for(
                'documents.student_profile',
                student_id=student_id,
                tab='previous-history'
            ))

        upload = request.files.get('attachment')
        stored_filename = None
        if upload and upload.filename:
            try:
                stored_filename = save_validated_upload(
                    upload,
                    Path(current_app.config.get(
                        'PRIVATE_DOCUMENTS_FOLDER',
                        os.path.join(current_app.instance_path, 'student_documents')
                    )) / 'previous_academic_records',
                    Config.ALLOWED_EXTENSIONS,
                    Config.MAX_CONTENT_LENGTH,
                )
            except UploadValidationError as error:
                flash(str(error), 'danger')
                return redirect(url_for(
                    'documents.student_profile',
                    student_id=student_id,
                    tab='previous-history'
                ))
            except OSError:
                current_app.logger.exception(
                    'Unable to store prior-school history file for student %s',
                    student_id
                )
                abort(500)

        file_path = (
            f'private/previous_academic_records/{stored_filename}'
            if stored_filename else None
        )
        record_id = query(
            """INSERT INTO student_previous_academic_records
               (school_id, student_id, previous_school, previous_grade, academic_year,
                record_type, subject_name, title, record_date, details,
                marks_obtained, total_marks, file_path, created_by)
               SELECT s.school_id, s.id, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s
               FROM students s
               JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
               WHERE s.id = %s AND s.school_id = %s AND u.school_id = %s""",
            (
                previous_school, previous_grade or None, academic_year or None,
                record_type, subject_name or None, title, record_date, details or None,
                marks_obtained, total_marks, file_path, session['user_id'],
                student_id, school_id, school_id,
            )
        )
        if not record_id:
            if stored_filename:
                stored_file = (
                    Path(current_app.config.get(
                        'PRIVATE_DOCUMENTS_FOLDER',
                        os.path.join(current_app.instance_path, 'student_documents')
                    )) / 'previous_academic_records' / stored_filename
                )
                try:
                    stored_file.unlink(missing_ok=True)
                except OSError:
                    current_app.logger.exception(
                        'Unable to clean up prior-school history file for student %s',
                        student_id
                    )
            flash('The previous-school record could not be saved.', 'danger')
            return redirect(url_for(
                'documents.student_profile',
                student_id=student_id,
                tab='previous-history'
            ))

        log_activity(
            session['user_id'],
            'PREVIOUS_ACADEMIC_RECORD_ADDED',
            f'Added {record_type} history record {record_id} for student {student_id}',
            school_id=school_id,
        )
        flash('Previous-school record added to the student history.', 'success')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='previous-history'
        ))

    certificates = query(
        """SELECT c.id, c.certificate_number, c.certificate_type, c.issued_date,
                  receipt.received_by_name, receipt.received_by_role, receipt.received_at
           FROM student_certificates c
           JOIN students s ON s.id = c.student_id AND s.school_id = %s
           LEFT JOIN student_certificate_receipts receipt
             ON receipt.certificate_id = c.id
            AND receipt.student_id = s.id
            AND receipt.school_id = s.school_id
           WHERE c.student_id = %s
           ORDER BY c.issued_date DESC, c.id DESC""",
        (school_id, student_id),
        fetch=True
    ) or []
    marksheet_receipts = query(
        """SELECT b.board_name, b.academic_session, b.class_level,
                  b.batch_reference, r.received_by_name, r.received_by_role,
                  r.received_at, candidate.external_roll_number
           FROM board_marksheet_receipts r
           JOIN board_marksheet_batches b
             ON b.id = r.batch_id AND b.school_id = r.school_id
           LEFT JOIN board_result_publications publication
             ON publication.batch_id = b.id AND publication.school_id = b.school_id
           LEFT JOIN board_result_candidates candidate
             ON candidate.publication_id = publication.id
            AND candidate.student_id = r.student_id
            AND candidate.school_id = r.school_id
           WHERE r.school_id = %s AND r.student_id = %s
           ORDER BY r.received_at DESC, r.id DESC""",
        (school_id, student_id),
        fetch=True
    ) or []
    available_marksheet_batches = query(
        """SELECT b.id, b.board_name, b.academic_session, b.class_level,
                  b.batch_reference, b.received_date,
                  b.total_marksheets - b.collected_count AS remaining_count,
                  candidate.external_roll_number
           FROM board_marksheet_batches b
           LEFT JOIN board_result_publications publication
             ON publication.batch_id = b.id AND publication.school_id = b.school_id
           LEFT JOIN board_result_candidates candidate
             ON candidate.publication_id = publication.id
            AND candidate.student_id = %s
            AND candidate.school_id = b.school_id
           WHERE b.school_id = %s
             AND b.collected_count < b.total_marksheets
             AND NOT EXISTS (
                 SELECT 1 FROM board_marksheet_receipts r
                 WHERE r.batch_id = b.id AND r.student_id = %s
             )
           ORDER BY b.received_date DESC, b.id DESC""",
        (student_id, school_id, student_id),
        fetch=True
    ) or []

    tab = request.args.get('tab', 'overview')
    if tab not in {'overview', 'certificates', 'previous-history', 'board-profile'}:
        tab = 'overview'
    previous_records = []
    previous_school_info = None
    academic_roll_records = []
    board_profiles = []
    academic_settings = None
    if tab == 'previous-history':
        previous_records = query(
            """SELECT r.*, u.username AS entered_by
               FROM student_previous_academic_records r
               LEFT JOIN users u ON u.id = r.created_by AND u.school_id = r.school_id
               WHERE r.student_id = %s AND r.school_id = %s
               ORDER BY r.academic_year DESC, r.record_date DESC, r.id DESC""",
            (student_id, school_id),
            fetch=True
        ) or []
        previous_school_info = query(
            """SELECT previous_school, previous_grade
               FROM admission_applications
               WHERE student_id = %s AND school_id = %s AND status = 'Enrolled'
               ORDER BY enrolled_at DESC, id DESC
               LIMIT 1""",
            (student_id, school_id),
            fetch_one=True
        )
    elif tab == 'overview':
        academic_roll_records = query(
            """SELECT grade_level, academic_session, record_type, roll_number, created_at
               FROM student_academic_roll_records
               WHERE school_id = %s AND student_id = %s
               ORDER BY academic_session DESC, record_type, grade_level""",
            (school_id, student_id),
            fetch=True
        ) or []
    elif tab == 'board-profile':
        board_profiles = query(
            """SELECT * FROM student_board_profiles
               WHERE school_id = %s AND student_id = %s
               ORDER BY academic_session DESC, grade_level, part""",
            (school_id, student_id),
            fetch=True
        ) or []
        academic_settings = query(
            """SELECT * FROM school_academic_settings WHERE school_id = %s""",
            (school_id,),
            fetch_one=True
        )
    return render_template(
        'documents/student_profile.html',
        student=student,
        tab=tab,
        certificate_types=CERTIFICATE_TYPES,
        certificates=certificates,
        marksheet_receipts=marksheet_receipts,
        available_marksheet_batches=available_marksheet_batches,
        previous_records=previous_records,
        previous_school_info=previous_school_info,
        academic_roll_records=academic_roll_records,
        board_profiles=board_profiles,
        academic_settings=academic_settings,
        grade_level=grade_level_from_name(student.get('grade_name')),
        class_streams=CLASS_11_12_STREAMS,
    )


@documents_bp.route('/documents/students/<int:student_id>/stream', methods=['POST'])
@login_required(['IT_Admin', 'Principal'])
def update_student_stream(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)

    grade_level = grade_level_from_name(student.get('grade_name'))
    stream = request.form.get('academic_stream', '').strip()
    if grade_level is not None and grade_level <= 8:
        valid_stream = stream == KG_TO_8_STREAM
    elif grade_level in {9, 10}:
        valid_stream = stream in SSC_STREAMS
    elif grade_level in {11, 12}:
        valid_stream = stream in CLASS_11_12_STREAMS
    else:
        valid_stream = False
    if not valid_stream:
        flash('Choose a valid stream for this grade level.', 'danger')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='overview'
        ))

    saved = transaction([(
        """UPDATE students SET academic_stream = %s
           WHERE id = %s AND school_id = %s""",
        (stream, student_id, student['school_id'])
    )])
    if not saved:
        flash('The student stream could not be saved.', 'danger')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='overview'
        ))

    log_activity(
        session['user_id'],
        'STUDENT_ACADEMIC_STREAM_UPDATED',
        f'Updated academic stream for student {student_id}',
        school_id=student['school_id'],
    )
    flash('Student stream updated.', 'success')
    return redirect(url_for(
        'documents.student_profile',
        student_id=student_id,
        tab='overview'
    ))


@documents_bp.route(
    '/documents/students/<int:student_id>/board-profile',
    methods=['POST']
)
@login_required(['IT_Admin', 'Principal'])
def update_student_board_profile(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)
    grade_level = grade_level_from_name(student.get('grade_name'))
    if grade_level not in {9, 10, 11, 12}:
        flash('External board profiles are available only for classes 9–12.', 'danger')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='board-profile',
        ))

    academic_session = request.form.get('academic_session', '').strip()
    board_name = request.form.get('board_name', '').strip()
    part = request.form.get('part', '').strip()
    registration_number = request.form.get('board_registration_number', '').strip()
    seat_roll_number = request.form.get('board_seat_roll_number', '').strip()
    exam_group = request.form.get('exam_group', '').strip()
    exam_center = request.form.get('exam_center', '').strip()
    roll_slip_issued = request.form.get('roll_slip_issued') == 'yes'
    if (
        not re.fullmatch(r'\d{4}(?:-\d{2,4})?', academic_session)
        or not board_name or len(board_name) > 120
        or part not in {'Part-I', 'Part-II'}
        or len(registration_number) > 60
        or len(seat_roll_number) > 60
        or len(exam_group) > 60
        or len(exam_center) > 150
    ):
        flash('Check the board name, academic session, Part-I/II, and roll fields.', 'danger')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='board-profile',
        ))

    duplicate = query(
        """SELECT id FROM student_board_profiles
           WHERE school_id = %s AND board_name = %s
             AND academic_session = %s
             AND board_seat_roll_number = %s
             AND student_id <> %s""",
        (
            student['school_id'], board_name, academic_session,
            seat_roll_number or None, student_id,
        ),
        fetch_one=True
    ) if seat_roll_number else None
    if duplicate:
        flash('This external board seat/roll number is already used for this session.', 'danger')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='board-profile',
        ))

    saved = query(
        """INSERT INTO student_board_profiles
           (school_id, student_id, board_name, academic_session, grade_level, part,
            board_registration_number, board_seat_roll_number, exam_group,
            exam_center, roll_slip_issued,
            roll_slip_issued_at, created_by)
           VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)
           ON DUPLICATE KEY UPDATE
             board_registration_number = VALUES(board_registration_number),
             board_seat_roll_number = VALUES(board_seat_roll_number),
             exam_group = VALUES(exam_group),
             exam_center = VALUES(exam_center),
             roll_slip_issued = VALUES(roll_slip_issued),
             roll_slip_issued_at = VALUES(roll_slip_issued_at),
             created_by = VALUES(created_by)""",
        (
            student['school_id'], student_id, board_name, academic_session,
            str(grade_level), part,
            registration_number or None,
            seat_roll_number or None,
            exam_group or None,
            exam_center or None,
            1 if roll_slip_issued else 0,
            datetime.now() if roll_slip_issued else None,
            session['user_id'],
        )
    )
    if saved:
        log_activity(
            session['user_id'],
            'STUDENT_BOARD_PROFILE_UPDATED',
            f'Updated class {grade_level} external board profile',
            school_id=student['school_id'],
        )
        flash('External board profile saved.', 'success')
    else:
        flash('External board profile could not be saved.', 'danger')
    return redirect(url_for(
        'documents.student_profile',
        student_id=student_id,
        tab='board-profile',
    ))


@documents_bp.route('/documents/students/<int:student_id>/internal-roll', methods=['POST'])
@login_required(['IT_Admin', 'Principal'])
def update_student_internal_roll(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)

    grade_level = grade_level_from_name(student.get('grade_name'))
    academic_session = request.form.get('academic_session', '').strip()
    roll_number = request.form.get('roll_number', '').strip()
    if (
        grade_level not in {9, 10, 11, 12}
        or not re.fullmatch(r'\d{4}(?:-\d{2,4})?', academic_session)
        or not roll_number or len(roll_number) > 40
    ):
        flash('Choose classes 9–12 and enter a valid academic session and internal roll number.', 'danger')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='overview'
        ))

    duplicate = query(
        """SELECT id FROM student_academic_roll_records
           WHERE school_id = %s AND grade_level = %s
             AND academic_session = %s AND record_type = 'Internal'
             AND roll_number = %s AND student_id <> %s""",
        (student['school_id'], str(grade_level), academic_session, roll_number, student_id),
        fetch_one=True
    )
    if duplicate:
        flash('This internal roll number is already used in that class and academic session.', 'danger')
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='overview'
        ))

    saved = query(
        """INSERT INTO student_academic_roll_records
           (school_id, student_id, grade_level, academic_session,
            record_type, roll_number, created_by)
           VALUES (%s, %s, %s, %s, 'Internal', %s, %s)
           ON DUPLICATE KEY UPDATE roll_number = VALUES(roll_number),
                                   created_by = VALUES(created_by)""",
        (
            student['school_id'], student_id, str(grade_level),
            academic_session, roll_number, session['user_id'],
        )
    )
    if not saved:
        flash('The internal roll number could not be saved.', 'danger')
    else:
        query(
            "UPDATE students SET roll_number = %s WHERE id = %s AND school_id = %s",
            (roll_number, student_id, student['school_id'])
        )
        log_activity(
            session['user_id'],
            'STUDENT_INTERNAL_ROLL_UPDATED',
            f'Updated class {grade_level} internal roll for student {student_id}',
            school_id=student['school_id'],
        )
        flash('Internal roll number saved.', 'success')
    return redirect(url_for(
        'documents.student_profile',
        student_id=student_id,
        tab='overview'
    ))


@documents_bp.route(
    '/documents/students/<int:student_id>/previous-records/<int:record_id>/file'
)
@login_required(['IT_Admin', 'Principal', 'Student'])
def previous_record_file(student_id, record_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if session.get('user_type') == 'Student':
        if student['user_id'] != session.get('user_id'):
            abort(404)
    elif not _can_view_student(student):
        abort(403)

    record = query(
        """SELECT file_path FROM student_previous_academic_records
           WHERE id = %s AND student_id = %s AND school_id = %s""",
        (record_id, student_id, student['school_id']),
        fetch_one=True
    )
    file_path = _previous_record_upload_path(record.get('file_path') if record else None)
    if not file_path:
        abort(404, description='This previous-school record file is no longer available.')
    return send_file(
        file_path,
        as_attachment=True,
        download_name=f'previous-school-record-{record_id}{file_path.suffix}'
    )


@documents_bp.route(
    '/documents/students/<int:student_id>/certificates/<int:certificate_id>/received',
    methods=['POST']
)
@login_required(['IT_Admin', 'Principal'])
def record_certificate_receipt(student_id, certificate_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)
    if request.form.get('mark_received') != 'yes':
        abort(400)

    school_id = student['school_id']
    certificate = query(
        """SELECT c.id FROM student_certificates c
           JOIN students s ON s.id = c.student_id
           WHERE c.id = %s AND c.student_id = %s AND s.school_id = %s""",
        (certificate_id, student_id, school_id),
        fetch_one=True
    )
    if not certificate:
        abort(404)

    existing_receipt = query(
        """SELECT id FROM student_certificate_receipts
           WHERE school_id = %s AND student_id = %s AND certificate_id = %s""",
        (school_id, student_id, certificate_id),
        fetch_one=True
    )
    if existing_receipt:
        flash('Receipt for this certificate is already recorded.', 'info')
    else:
        receipt_id = query(
            """INSERT INTO student_certificate_receipts
               (school_id, student_id, certificate_id, received_by_user_id,
                received_by_name, received_by_role)
               VALUES (%s, %s, %s, %s, %s, %s)""",
            (
                school_id,
                student_id,
                certificate_id,
                session['user_id'],
                session.get('username') or 'Staff',
                session.get('user_type') or 'Staff',
            )
        )
        if receipt_id:
            flash('Certificate receipt recorded.', 'success')
        else:
            flash('The certificate receipt could not be recorded. Please try again.', 'danger')

    return redirect(url_for('documents.student_profile', student_id=student_id, tab='certificates'))


@documents_bp.route('/board-marksheets', methods=['GET', 'POST'])
@login_required(['IT_Admin', 'FA', 'Principal'])
def board_marksheets():
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    if request.method == 'POST':
        board_name = request.form.get('board_name', '').strip()
        academic_session = request.form.get('academic_session', '').strip()
        class_level = request.form.get('class_level', '').strip()
        batch_reference = request.form.get('batch_reference', '').strip()
        notes = request.form.get('notes', '').strip()
        document_type = request.form.get('document_type', 'DMC').strip()
        storage_location = request.form.get('storage_location', '').strip()
        received_raw = request.form.get('received_date', '').strip()
        total_raw = request.form.get('total_marksheets', '').strip()
        try:
            received_date = date.fromisoformat(received_raw)
            total_marksheets = int(total_raw)
        except (TypeError, ValueError):
            flash('Enter a valid received date and marksheet count.', 'danger')
            return redirect(url_for('documents.board_marksheets'))
        if (
            not board_name or len(board_name) > 120
            or not re.fullmatch(r'\d{4}(?:-\d{2,4})?', academic_session)
            or class_level not in {'9', '10', '11', '12'}
            or len(batch_reference) > 80
            or len(notes) > 500
            or document_type not in {'Roll Slip','DMC','Pass Certificate / Sanad','Character Certificate','Migration Certificate','Other'}
            or len(storage_location) > 150
            or total_marksheets < 1
            or total_marksheets > 100000
            or received_date > date.today()
        ):
            flash('Check the board, session, class (9–12), reference, date, and marksheet count.', 'danger')
            return redirect(url_for('documents.board_marksheets'))

        batch_id = query(
            """INSERT INTO board_marksheet_batches
               (school_id, board_name, academic_session, class_level, batch_reference,
                received_date, total_marksheets, notes, received_by_user_id,
                received_by_name, received_by_role, document_type,
                storage_location, received_quantity)
               VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)""",
            (
                school_id, board_name, academic_session, class_level,
                batch_reference or None, received_date, total_marksheets,
                notes or None, session['user_id'], session.get('username') or 'Staff',
                session.get('user_type') or 'Staff', document_type,
                storage_location or None, total_marksheets,
            )
        )
        if not batch_id:
            flash('The batch could not be saved. Check that its reference is unique for this school.', 'danger')
            return redirect(url_for('documents.board_marksheets'))
        flash('Board marksheet batch recorded. Search for students to record collection.', 'success')
        return redirect(url_for('documents.board_marksheet_batch', batch_id=batch_id))

    page = max(request.args.get('page', 1, type=int) or 1, 1)
    count_row = query(
        "SELECT COUNT(*) AS total FROM board_marksheet_batches WHERE school_id = %s",
        (school_id,),
        fetch_one=True
    ) or {}
    total_batches = int(count_row.get('total') or 0)
    total_pages = max((total_batches + STUDENT_PAGE_SIZE - 1) // STUDENT_PAGE_SIZE, 1)
    page = min(page, total_pages)
    batches = query(
        """SELECT b.*, b.total_marksheets - b.collected_count AS remaining_count
           FROM board_marksheet_batches b
           WHERE b.school_id = %s
           ORDER BY b.received_date DESC, b.id DESC
           LIMIT %s OFFSET %s""",
        (school_id, STUDENT_PAGE_SIZE, (page - 1) * STUDENT_PAGE_SIZE),
        fetch=True
    ) or []
    return render_template(
        'documents/board_marksheets.html',
        batches=batches,
        page=page,
        total_pages=total_pages,
        total_batches=total_batches,
        today=date.today(),
    )


@documents_bp.route('/board-marksheets/<int:batch_id>')
@login_required(['IT_Admin', 'FA', 'Principal'])
def board_marksheet_batch(batch_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    batch = query(
        """SELECT b.*, b.total_marksheets - b.collected_count AS remaining_count
           FROM board_marksheet_batches b
           WHERE b.id = %s AND b.school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not batch:
        abort(404)

    publication = query(
        """SELECT id, published_at
           FROM board_result_publications
           WHERE batch_id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    grade_ids = _grade_ids_for_level(school_id, batch['class_level'])
    search = request.args.get('search', '').strip()
    student_page = max(request.args.get('student_page', 1, type=int) or 1, 1)
    students = []
    student_total = 0
    student_total_pages = 1
    if len(search) >= 2 and grade_ids:
        prefix = search.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_') + '%'
        grade_placeholders = ', '.join(['%s'] * len(grade_ids))
        count_row = query(
            f"""SELECT COUNT(DISTINCT s.id) AS total
                FROM students s
                JOIN sections sec ON sec.id = s.section_id
                JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
                LEFT JOIN board_result_publications publication
                  ON publication.batch_id = %s AND publication.school_id = s.school_id
                LEFT JOIN board_result_candidates candidate
                  ON candidate.publication_id = publication.id
                 AND candidate.student_id = s.id
                 AND candidate.school_id = s.school_id
                WHERE g.id IN ({grade_placeholders})
                  AND s.school_id = %s
                  AND (s.name LIKE %s OR s.student_system_id LIKE %s
                       OR s.roll_number LIKE %s OR candidate.external_roll_number LIKE %s)""",
            (batch_id, *grade_ids, school_id, prefix, prefix, prefix, prefix),
            fetch_one=True
        ) or {}
        student_total = int(count_row.get('total') or 0)
        student_total_pages = max((student_total + STUDENT_PAGE_SIZE - 1) // STUDENT_PAGE_SIZE, 1)
        student_page = min(student_page, student_total_pages)
        students = query(
            f"""SELECT s.id, s.name, s.student_system_id, s.roll_number, s.status,
                      candidate.external_roll_number,
                      receipt.id AS receipt_id, receipt.received_by_name,
                      receipt.received_by_role, receipt.received_at
               FROM students s
               JOIN sections sec ON sec.id = s.section_id
               JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
               LEFT JOIN board_result_publications publication
                 ON publication.batch_id = %s AND publication.school_id = s.school_id
               LEFT JOIN board_result_candidates candidate
                 ON candidate.publication_id = publication.id
                AND candidate.student_id = s.id
                AND candidate.school_id = s.school_id
               LEFT JOIN board_marksheet_receipts receipt
                 ON receipt.batch_id = %s AND receipt.student_id = s.id
                AND receipt.school_id = s.school_id
               WHERE g.id IN ({grade_placeholders})
                 AND s.school_id = %s
                 AND (s.name LIKE %s OR s.student_system_id LIKE %s
                      OR s.roll_number LIKE %s OR candidate.external_roll_number LIKE %s)
               ORDER BY s.name, s.id
               LIMIT %s OFFSET %s""",
            (
                batch_id, batch_id, *grade_ids, school_id,
                prefix, prefix, prefix, prefix,
                STUDENT_PAGE_SIZE, (student_page - 1) * STUDENT_PAGE_SIZE,
            ),
            fetch=True
        ) or []

    receipt_page = max(request.args.get('receipt_page', 1, type=int) or 1, 1)
    receipt_count = query(
        "SELECT COUNT(*) AS total FROM board_marksheet_receipts WHERE school_id = %s AND batch_id = %s",
        (school_id, batch_id),
        fetch_one=True
    ) or {}
    total_receipts = int(receipt_count.get('total') or 0)
    receipt_total_pages = max((total_receipts + STUDENT_PAGE_SIZE - 1) // STUDENT_PAGE_SIZE, 1)
    receipt_page = min(receipt_page, receipt_total_pages)
    receipts = query(
        """SELECT r.student_id, s.name AS student_name, s.student_system_id,
                  s.roll_number, candidate.external_roll_number,
                  r.received_by_name, r.received_by_role, r.received_at
           FROM board_marksheet_receipts r
           JOIN students s ON s.id = r.student_id AND s.school_id = r.school_id
           LEFT JOIN board_result_publications publication
             ON publication.batch_id = r.batch_id AND publication.school_id = r.school_id
           LEFT JOIN board_result_candidates candidate
             ON candidate.publication_id = publication.id
            AND candidate.student_id = r.student_id
            AND candidate.school_id = r.school_id
           WHERE r.school_id = %s AND r.batch_id = %s
           ORDER BY r.received_at DESC, r.id DESC
           LIMIT %s OFFSET %s""",
        (school_id, batch_id, STUDENT_PAGE_SIZE, (receipt_page - 1) * STUDENT_PAGE_SIZE),
        fetch=True
    ) or []
    return render_template(
        'documents/board_marksheet_batch.html',
        batch=batch,
        publication=publication,
        grade_available=bool(grade_ids),
        search=search,
        students=students,
        student_page=student_page,
        student_total_pages=student_total_pages,
        student_total=student_total,
        receipts=receipts,
        receipt_page=receipt_page,
        receipt_total_pages=receipt_total_pages,
        total_receipts=total_receipts,
    )


def _ensure_board_result_publication(batch_id, school_id):
    publication = query(
        """SELECT id, published_at FROM board_result_publications
           WHERE batch_id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if publication:
        return publication

    query(
        """INSERT INTO board_result_publications (school_id, batch_id, created_by)
           SELECT b.school_id, b.id, %s
           FROM board_marksheet_batches b
           WHERE b.id = %s AND b.school_id = %s
           ON DUPLICATE KEY UPDATE batch_id = VALUES(batch_id)""",
        (session['user_id'], batch_id, school_id)
    )
    return query(
        """SELECT id, published_at FROM board_result_publications
           WHERE batch_id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )


@documents_bp.route('/board-marksheets/<int:batch_id>/results')
@login_required(['IT_Admin', 'FA', 'Principal'])
def board_results(batch_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    batch = query(
        """SELECT * FROM board_marksheet_batches
           WHERE id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not batch:
        abort(404)

    publication = _ensure_board_result_publication(batch_id, school_id)
    if not publication:
        current_app.logger.error(
            'Unable to initialize board results for batch %s in school %s',
            batch_id,
            school_id,
        )
        abort(500)

    grade_ids = _grade_ids_for_level(school_id, batch['class_level'])
    grade_placeholders = ', '.join(['%s'] * len(grade_ids))
    search = request.args.get('search', '').strip()
    page = max(request.args.get('page', 1, type=int) or 1, 1)
    students = []
    total_students = 0
    total_pages = 1
    if grade_ids:
        where_sql = ''
        search_params = []
        if search:
            escaped_search = search.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_')
            pattern = f"%{escaped_search}%"
            where_sql = """AND (s.name LIKE %s OR s.student_system_id LIKE %s
                               OR s.roll_number LIKE %s
                               OR candidate.external_roll_number LIKE %s)"""
            search_params = [pattern] * 4
        count_row = query(
            f"""SELECT COUNT(DISTINCT s.id) AS total
                FROM students s
                JOIN sections sec ON sec.id = s.section_id
                JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
                JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
                LEFT JOIN board_result_candidates candidate
                  ON candidate.publication_id = %s
                 AND candidate.student_id = s.id
                 AND candidate.school_id = s.school_id
                WHERE g.id IN ({grade_placeholders})
                  AND s.school_id = %s AND s.status = 'Active'
                  AND u.school_id = %s {where_sql}""",
            (
                publication['id'], *grade_ids, school_id, school_id,
                *search_params,
            ),
            fetch_one=True
        ) or {}
        total_students = int(count_row.get('total') or 0)
        total_pages = max((total_students + STUDENT_PAGE_SIZE - 1) // STUDENT_PAGE_SIZE, 1)
        page = min(page, total_pages)
        students = query(
            f"""SELECT s.id, s.name, s.student_system_id, s.roll_number,
                       candidate.id AS candidate_id, candidate.external_roll_number,
                       (SELECT COUNT(*) FROM board_result_entries entry
                        WHERE entry.candidate_id = candidate.id
                          AND entry.school_id = s.school_id) AS subject_count
                FROM students s
                JOIN sections sec ON sec.id = s.section_id
                JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
                JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
                LEFT JOIN board_result_candidates candidate
                  ON candidate.publication_id = %s
                 AND candidate.student_id = s.id
                 AND candidate.school_id = s.school_id
                WHERE g.id IN ({grade_placeholders})
                  AND s.school_id = %s AND s.status = 'Active'
                  AND u.school_id = %s {where_sql}
                ORDER BY sec.name, s.roll_number, s.name
                LIMIT %s OFFSET %s""",
            (
                publication['id'], *grade_ids, school_id, school_id,
                *search_params, STUDENT_PAGE_SIZE, (page - 1) * STUDENT_PAGE_SIZE,
            ),
            fetch=True
        ) or []

    completed_row = query(
        """SELECT COUNT(DISTINCT candidate.student_id) AS total
           FROM board_result_candidates candidate
           WHERE candidate.publication_id = %s AND candidate.school_id = %s
             AND EXISTS (
                 SELECT 1 FROM board_result_entries entry
                 WHERE entry.candidate_id = candidate.id
                   AND entry.school_id = candidate.school_id
             )""",
        (publication['id'], school_id),
        fetch_one=True
    ) or {}
    return render_template(
        'documents/board_results.html',
        batch=batch,
        publication=publication,
        students=students,
        search=search,
        page=page,
        total_pages=total_pages,
        total_students=total_students,
        completed_students=int(completed_row.get('total') or 0),
        grade_available=bool(grade_ids),
    )


@documents_bp.route(
    '/board-marksheets/<int:batch_id>/results/<int:student_id>',
    methods=['GET', 'POST']
)
@login_required(['IT_Admin', 'FA', 'Principal'])
def board_result_student(batch_id, student_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    base_batch = query(
        """SELECT * FROM board_marksheet_batches
           WHERE id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not base_batch:
        abort(404)
    publication = _ensure_board_result_publication(batch_id, school_id)
    if not publication:
        abort(500)

    batch = query(
        """SELECT b.*, publication.id AS publication_id,
                  publication.published_at
           FROM board_marksheet_batches b
           JOIN board_result_publications publication
             ON publication.batch_id = b.id AND publication.school_id = b.school_id
           WHERE b.id = %s AND b.school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not batch:
        abort(404)
    if batch.get('published_at'):
        abort(409, description='Published board results can no longer be changed.')

    grade_ids = _grade_ids_for_level(school_id, batch['class_level'])
    if not grade_ids:
        flash(f'Create a school grade for class {batch["class_level"]} before entering results.', 'danger')
        return redirect(url_for('documents.board_results', batch_id=batch_id))

    grade_placeholders = ', '.join(['%s'] * len(grade_ids))
    student = query(
        f"""SELECT s.id, s.name, s.student_system_id, s.roll_number,
                   sec.name AS section_name, g.name AS grade_name,
                   s.academic_stream
            FROM students s
            JOIN sections sec ON sec.id = s.section_id
            JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
            JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
            WHERE s.id = %s AND s.school_id = %s AND u.school_id = %s
              AND g.id IN ({grade_placeholders})""",
        (student_id, school_id, school_id, *grade_ids),
        fetch_one=True
    )
    if not student:
        abort(404)

    candidate = query(
        """SELECT id, external_roll_number
           FROM board_result_candidates
           WHERE publication_id = %s AND student_id = %s AND school_id = %s""",
        (batch['publication_id'], student_id, school_id),
        fetch_one=True
    )
    entries = query(
        """SELECT subject_name, theory_marks, practical_marks,
                  marks_obtained, total_marks, board_grade_gpa, grade_label
           FROM board_result_entries
           WHERE candidate_id = %s AND school_id = %s
           ORDER BY subject_name""",
        (candidate['id'], school_id),
        fetch=True
    ) if candidate else []

    if request.method == 'POST':
        external_roll_number = request.form.get('external_roll_number', '').strip()
        subject_names = request.form.getlist('subject_name')
        marks_values = request.form.getlist('marks_obtained')
        totals_values = request.form.getlist('total_marks')
        theory_values = request.form.getlist('theory_marks')
        practical_values = request.form.getlist('practical_marks')
        grade_values = request.form.getlist('board_grade_gpa')
        if (
            not external_roll_number or len(external_roll_number) > 40
            or not subject_names or len(subject_names) > 40
            or len(subject_names) != len(marks_values)
            or len(subject_names) != len(totals_values)
        ):
            flash('Enter the board roll number and at least one valid subject result.', 'danger')
            return redirect(url_for(
                'documents.board_result_student',
                batch_id=batch_id,
                student_id=student_id,
            ))

        normalized_names = [name.strip() for name in subject_names]
        if any(not name or len(name) > 100 for name in normalized_names):
            flash('Each subject name is required and must be 100 characters or fewer.', 'danger')
            return redirect(url_for(
                'documents.board_result_student',
                batch_id=batch_id,
                student_id=student_id,
            ))
        if len({name.casefold() for name in normalized_names}) != len(normalized_names):
            flash('A subject can only be entered once for this result.', 'danger')
            return redirect(url_for(
                'documents.board_result_student',
                batch_id=batch_id,
                student_id=student_id,
            ))

        result_values = []
        try:
            for index, (subject_name, raw_mark, raw_total) in enumerate(zip(
                normalized_names, marks_values, totals_values
            )):
                mark = Decimal(raw_mark)
                total = Decimal(raw_total)
                if (
                    not mark.is_finite() or not total.is_finite()
                    or mark < 0 or total <= 0 or mark > total
                    or mark.as_tuple().exponent < -2
                    or total.as_tuple().exponent < -2
                ):
                    raise InvalidOperation
                theory = Decimal(theory_values[index]) if index < len(theory_values) and theory_values[index].strip() else None
                practical = Decimal(practical_values[index]) if index < len(practical_values) and practical_values[index].strip() else None
                if theory is not None and (not theory.is_finite() or theory < 0):
                    raise InvalidOperation
                if practical is not None and (not practical.is_finite() or practical < 0):
                    raise InvalidOperation
                if theory is not None and practical is not None and theory + practical > mark:
                    raise InvalidOperation
                grade_gpa = (
                    grade_values[index].strip()[:30]
                    if index < len(grade_values) and grade_values[index].strip()
                    else None
                )
                grade_eval = evaluate_percentage(
                    mark,
                    total,
                    batch['class_level'],
                    batch['academic_session'],
                    'External',
                )
                result_values.append((
                    subject_name,
                    theory,
                    practical,
                    mark,
                    total,
                    grade_gpa or grade_eval['grade'],
                    grade_eval['grade'],
                ))
        except (TypeError, ValueError, InvalidOperation):
            flash('Marks must be valid, non-negative, and no greater than the total marks.', 'danger')
            return redirect(url_for(
                'documents.board_result_student',
                batch_id=batch_id,
                student_id=student_id,
            ))

        duplicate_roll = query(
            """SELECT id FROM board_result_candidates
               WHERE publication_id = %s AND school_id = %s
                 AND external_roll_number = %s AND student_id <> %s""",
            (batch['publication_id'], school_id, external_roll_number, student_id),
            fetch_one=True
        )
        if duplicate_roll:
            flash('That external roll number is already assigned in this board result batch.', 'danger')
            return redirect(url_for(
                'documents.board_result_student',
                batch_id=batch_id,
                student_id=student_id,
            ))

        candidate_id = candidate['id'] if candidate else query(
            """INSERT INTO board_result_candidates
               (school_id, publication_id, student_id, external_roll_number, created_by)
               SELECT %s, %s, s.id, %s, %s
               FROM students s
               WHERE s.id = %s AND s.school_id = %s""",
            (
                school_id, batch['publication_id'], external_roll_number,
                session['user_id'], student_id, school_id,
            )
        )
        if not candidate_id:
            flash('The external roll number could not be saved.', 'danger')
            return redirect(url_for(
                'documents.board_result_student',
                batch_id=batch_id,
                student_id=student_id,
            ))

        writes = []
        if candidate:
            writes.append((
                """UPDATE board_result_candidates
                   SET external_roll_number = %s
                   WHERE id = %s AND school_id = %s AND publication_id = %s""",
                (external_roll_number, candidate_id, school_id, batch['publication_id']),
            ))
        writes.append((
            """DELETE FROM board_result_entries
               WHERE candidate_id = %s AND school_id = %s""",
            (candidate_id, school_id),
        ))
        writes.extend(
            (
                """INSERT INTO board_result_entries
                   (school_id, candidate_id, subject_name, theory_marks,
                    practical_marks, marks_obtained, total_marks,
                    board_grade_gpa, grade_label)
                   VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)""",
                (
                    school_id,
                    candidate_id,
                    result_value[0],
                    result_value[1],
                    result_value[2],
                    result_value[3],
                    result_value[4],
                    result_value[5],
                    result_value[6],
                ),
            )
            for result_value in result_values
        )
        if not transaction(writes):
            if not candidate:
                query(
                    """DELETE FROM board_result_candidates
                       WHERE id = %s AND school_id = %s AND publication_id = %s""",
                    (candidate_id, school_id, batch['publication_id'])
                )
            flash('Board results could not be saved. No subject marks were changed.', 'danger')
            return redirect(url_for(
                'documents.board_result_student',
                batch_id=batch_id,
                student_id=student_id,
            ))

        log_activity(
            session['user_id'],
            'BOARD_RESULT_RECORDED',
            f'Recorded class {batch["class_level"]} board results for student {student_id}',
            school_id=school_id,
        )
        flash('Board roll number and subject results saved.', 'success')
        return redirect(url_for('documents.board_results', batch_id=batch_id))

    return render_template(
        'documents/board_result_student.html',
        batch=batch,
        student=student,
        candidate=candidate,
        entries=entries or [],
    )


@documents_bp.route(
    '/board-marksheets/<int:batch_id>/results/publish',
    methods=['POST']
)
@login_required(['IT_Admin', 'FA', 'Principal'])
def publish_board_results(batch_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    base_batch = query(
        """SELECT id FROM board_marksheet_batches
           WHERE id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not base_batch:
        abort(404)
    publication = _ensure_board_result_publication(batch_id, school_id)
    if not publication:
        abort(500)

    batch = query(
        """SELECT b.*, publication.id AS publication_id,
                  publication.published_at
           FROM board_marksheet_batches b
           JOIN board_result_publications publication
             ON publication.batch_id = b.id AND publication.school_id = b.school_id
           WHERE b.id = %s AND b.school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not batch:
        abort(404)
    if batch['published_at']:
        flash('Board results have already been published to the class.', 'info')
        return redirect(url_for('documents.board_results', batch_id=batch_id))

    grade_ids = _grade_ids_for_level(school_id, batch['class_level'])
    if not grade_ids:
        flash(f'No school grade is configured as class {batch["class_level"]}.', 'danger')
        return redirect(url_for('documents.board_results', batch_id=batch_id))
    grade_placeholders = ', '.join(['%s'] * len(grade_ids))
    roster = query(
        f"""SELECT COUNT(DISTINCT s.id) AS total
            FROM students s
            JOIN sections sec ON sec.id = s.section_id
            JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
            JOIN users u ON u.id = s.user_id AND u.school_id = s.school_id
            WHERE s.school_id = %s AND s.status = 'Active'
              AND u.school_id = %s AND g.id IN ({grade_placeholders})""",
        (school_id, school_id, *grade_ids),
        fetch_one=True
    ) or {}
    completed = query(
        """SELECT COUNT(DISTINCT candidate.student_id) AS total
           FROM board_result_candidates candidate
           WHERE candidate.publication_id = %s AND candidate.school_id = %s
             AND EXISTS (
                 SELECT 1 FROM board_result_entries entry
                 WHERE entry.candidate_id = candidate.id
                   AND entry.school_id = candidate.school_id
             )""",
        (batch['publication_id'], school_id),
        fetch_one=True
    ) or {}
    required_count = int(roster.get('total') or 0)
    completed_count = int(completed.get('total') or 0)
    if required_count == 0 or completed_count != required_count:
        flash(
            f'Record results for every active class {batch["class_level"]} student '
            f'before publishing ({completed_count} of {required_count} complete).',
            'danger'
        )
        return redirect(url_for('documents.board_results', batch_id=batch_id))

    title = f'Class {batch["class_level"]} Board Results Available'
    content = (
        f'{batch["board_name"]} results for class {batch["class_level"]} '
        f'({batch["academic_session"]}) are now available in the student portal.'
    )
    writes = []
    for grade_id in grade_ids:
        writes.append((
            """INSERT INTO announcements
               (school_id, title, content, posted_by, target_role, grade_id,
                is_active, priority, category)
               VALUES (%s, %s, %s, %s, 'Student', %s, 1, 'High', 'Exam')""",
            (school_id, title, content, session['user_id'], grade_id),
        ))
    writes.append((
        """UPDATE board_result_publications
           SET published_at = NOW()
           WHERE id = %s AND school_id = %s AND published_at IS NULL""",
        (batch['publication_id'], school_id),
    ))
    if not transaction(writes, require_affected_rows=True):
        flash('Board results could not be published. Check the application log and try again.', 'danger')
        return redirect(url_for('documents.board_results', batch_id=batch_id))

    log_activity(
        session['user_id'],
        'BOARD_RESULTS_PUBLISHED',
        f'Published class {batch["class_level"]} board results for {batch["academic_session"]}',
        school_id=school_id,
    )
    flash('Board results published and a class Notice Board announcement was created.', 'success')
    return redirect(url_for('documents.board_results', batch_id=batch_id))


@documents_bp.route(
    '/board-marksheets/<int:batch_id>/import',
    methods=['GET', 'POST']
)
@login_required(['IT_Admin', 'FA', 'Principal'])
def board_results_import(batch_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)

    batch = query(
        """SELECT * FROM board_marksheet_batches
           WHERE id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not batch:
        abort(404)

    preview = session.get('board_result_import_preview')
    if request.method == 'POST':
        action = request.form.get('action', 'preview')
        if action == 'commit':
            preview = preview or session.get('board_result_import_preview')
            if not preview or preview.get('batch_id') != batch_id:
                flash('Preview the CSV again before importing.', 'danger')
                return redirect(url_for(
                    'documents.board_results_import',
                    batch_id=batch_id,
                ))
            rows = preview.get('valid_rows', [])
            if not rows:
                flash('There are no valid rows to import.', 'danger')
                return redirect(url_for(
                    'documents.board_results_import',
                    batch_id=batch_id,
                ))

            publication = _ensure_board_result_publication(batch_id, school_id)
            if not publication:
                abort(500)
            writes = []
            for row in rows:
                candidate_id = query(
                    """SELECT id FROM board_result_candidates
                       WHERE publication_id = %s AND student_id = %s
                         AND school_id = %s""",
                    (publication['id'], row['student_id'], school_id),
                    fetch_one=True
                )
                if candidate_id:
                    writes.append((
                        """UPDATE board_result_candidates
                           SET external_roll_number = %s
                           WHERE id = %s AND school_id = %s""",
                        (row['external_roll_number'], candidate_id['id'], school_id),
                    ))
                    candidate_result_id = candidate_id['id']
                else:
                    candidate_result_id = query(
                        """INSERT INTO board_result_candidates
                           (school_id, publication_id, student_id,
                            external_roll_number, created_by)
                           VALUES (%s, %s, %s, %s, %s)""",
                        (
                            school_id, publication['id'], row['student_id'],
                            row['external_roll_number'], session['user_id'],
                        )
                    )
                    if not candidate_result_id:
                        continue
                writes.append((
                    """DELETE FROM board_result_entries
                       WHERE candidate_id = %s AND school_id = %s""",
                    (candidate_result_id, school_id),
                ))
                for result in row['subjects']:
                    writes.append((
                        """INSERT INTO board_result_entries
                           (school_id, candidate_id, subject_name,
                            theory_marks, practical_marks, marks_obtained,
                            total_marks, board_grade_gpa, grade_label,
                            source, result_status)
                           VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s,
                                   'CSV', 'Published')""",
                        (
                            school_id,
                            candidate_result_id,
                            result['subject_name'],
                            result['theory_marks'],
                            result['practical_marks'],
                            result['marks_obtained'],
                            result['total_marks'],
                            result['board_grade_gpa'],
                            result['grade_label'],
                        ),
                    ))
            if not transaction(writes):
                flash('CSV results could not be committed.', 'danger')
            else:
                query(
                    """UPDATE board_result_import_batches
                       SET status = 'Imported', imported_rows = %s,
                           imported_at = NOW()
                       WHERE id = %s AND school_id = %s""",
                    (len(rows), preview['import_batch_id'], school_id)
                )
                log_activity(
                    session['user_id'],
                    'BOARD_RESULT_CSV_IMPORTED',
                    f"Imported {len(rows)} board result students",
                    school_id=school_id,
                )
                flash(f'{len(rows)} student result records imported.', 'success')
            session.pop('board_result_import_preview', None)
            return redirect(url_for(
                'documents.board_results_import',
                batch_id=batch_id,
            ))

        upload = request.files.get('csv_file')
        if not upload or not upload.filename:
            flash('Choose a CSV file.', 'danger')
            return redirect(url_for(
                'documents.board_results_import',
                batch_id=batch_id,
            ))
        if not upload.filename.lower().endswith('.csv'):
            flash('Only CSV files can be imported.', 'danger')
            return redirect(url_for(
                'documents.board_results_import',
                batch_id=batch_id,
            ))
        content = upload.stream.read(Config.MAX_CONTENT_LENGTH + 1)
        if not content or len(content) > Config.MAX_CONTENT_LENGTH:
            flash('CSV is empty or larger than the upload limit.', 'danger')
            return redirect(url_for(
                'documents.board_results_import',
                batch_id=batch_id,
            ))
        try:
            text_stream = io.StringIO(content.decode('utf-8-sig'))
            reader = csv.DictReader(text_stream)
            required_headers = {
                'gr_number',
                'external_roll_number',
                'subject_name',
                'theory_marks',
                'practical_marks',
                'total_marks',
            }
            if not reader.fieldnames or not required_headers.issubset(
                {name.strip() for name in reader.fieldnames}
            ):
                flash(
                    'CSV headers must include gr_number, external_roll_number, subject_name, theory_marks, practical_marks, and total_marks.',
                    'danger'
                )
                return redirect(url_for(
                    'documents.board_results_import',
                    batch_id=batch_id,
                ))

            import_batch_id = query(
                """INSERT INTO board_result_import_batches
                   (school_id, academic_session, class_level, board_name,
                    original_filename, status, uploaded_by)
                   VALUES (%s, %s, %s, %s, %s, 'Preview', %s)""",
                (
                    school_id,
                    batch['academic_session'],
                    batch['class_level'],
                    batch['board_name'],
                    upload.filename[:255],
                    session['user_id'],
                )
            )
            if not import_batch_id:
                flash('The import batch could not be created.', 'danger')
                return redirect(url_for(
                    'documents.board_results_import',
                    batch_id=batch_id,
                ))

            grouped = {}
            errors = []
            row_number = 1
            for row in reader:
                row_number += 1
                lookup_gr = (row.get('gr_number') or '').strip()
                external_roll = (row.get('external_roll_number') or '').strip()
                subject_name = (row.get('subject_name') or '').strip()
                theory_raw = (row.get('theory_marks') or '').strip()
                practical_raw = (row.get('practical_marks') or '').strip()
                total_raw = (row.get('total_marks') or '').strip()
                board_gpa = (row.get('board_grade_gpa') or '').strip()[:30] or None
                if not lookup_gr or not external_roll or not subject_name or not total_raw:
                    errors.append({
                        'row_number': row_number,
                        'lookup_key': lookup_gr or external_roll,
                        'raw_row': str(row),
                        'error_message': 'GR number, external roll, subject, and total marks are required.',
                    })
                    continue
                student = query(
                    """SELECT id FROM students
                       WHERE school_id = %s AND gr_number = %s
                       LIMIT 1""",
                    (school_id, lookup_gr),
                    fetch_one=True
                )
                if not student:
                    student = query(
                        """SELECT s.id FROM students s
                           JOIN student_academic_roll_records roll
                             ON roll.student_id = s.id
                            AND roll.school_id = s.school_id
                            AND roll.record_type = 'External'
                           WHERE s.school_id = %s
                             AND roll.roll_number = %s
                             AND roll.academic_session = %s
                             AND roll.grade_level = %s
                           LIMIT 1""",
                        (
                            school_id,
                            external_roll,
                            batch['academic_session'],
                            batch['class_level'],
                        ),
                        fetch_one=True
                    )
                if not student:
                    errors.append({
                        'row_number': row_number,
                        'lookup_key': lookup_gr or external_roll,
                        'raw_row': str(row),
                        'error_message': 'No matching student was found for this GR or external roll number.',
                    })
                    continue
                try:
                    theory = Decimal(theory_raw) if theory_raw else Decimal('0')
                    practical = Decimal(practical_raw) if practical_raw else Decimal('0')
                    total = Decimal(total_raw)
                    marks = theory + practical
                    if (
                        theory < 0 or practical < 0 or total <= 0
                        or marks > total or not total.is_finite()
                        or not theory.is_finite() or not practical.is_finite()
                    ):
                        raise InvalidOperation
                except (InvalidOperation, ValueError):
                    errors.append({
                        'row_number': row_number,
                        'lookup_key': lookup_gr or external_roll,
                        'raw_row': str(row),
                        'error_message': 'Theory/practical/total marks are invalid.',
                    })
                    continue

                grade_eval = evaluate_percentage(
                    marks,
                    total,
                    batch['class_level'],
                    batch['academic_session'],
                    'External',
                )
                grouped.setdefault(student['id'], {
                    'student_id': student['id'],
                    'external_roll_number': external_roll,
                    'subjects': [],
                })
                grouped[student['id']]['subjects'].append({
                    'subject_name': subject_name[:100],
                    'theory_marks': float(theory),
                    'practical_marks': float(practical),
                    'marks_obtained': float(marks),
                    'total_marks': float(total),
                    'board_grade_gpa': board_gpa,
                    'grade_label': grade_eval['grade'],
                })

            writes = [
                (
                    """INSERT INTO board_result_import_errors
                       (batch_id, school_id, source_row_number, lookup_key, raw_row, error_message)
                       VALUES (%s, %s, %s, %s, %s, %s)""",
                    (
                        import_batch_id,
                        school_id,
                        error['row_number'],
                        error['lookup_key'],
                        error['raw_row'],
                        error['error_message'],
                    ),
                )
                for error in errors
            ]
            if writes:
                if not transaction(writes):
                    session.pop('board_result_import_preview', None)
                    query(
                        """UPDATE board_result_import_batches
                           SET status = 'Rejected'
                           WHERE id = %s AND school_id = %s AND status = 'Preview'""",
                        (import_batch_id, school_id)
                    )
                    flash(
                        'CSV validation errors could not be saved. Upload the file again to retry.',
                        'danger'
                    )
                    return redirect(url_for(
                        'documents.board_results_import',
                        batch_id=batch_id,
                    ))
            query(
                """UPDATE board_result_import_batches
                   SET status = 'Validated',
                       total_rows = %s,
                       valid_rows = %s,
                       error_rows = %s
                   WHERE id = %s AND school_id = %s""",
                (
                    row_number,
                    len(grouped),
                    len(errors),
                    import_batch_id,
                    school_id,
                )
            )
            preview = {
                'batch_id': batch_id,
                'import_batch_id': import_batch_id,
                'valid_rows': list(grouped.values()),
                'errors': errors,
            }
            session['board_result_import_preview'] = preview
        except (UnicodeDecodeError, csv.Error):
            flash('The CSV could not be read. Save it as UTF-8 CSV and try again.', 'danger')

    return render_template(
        'documents/board_results_import.html',
        batch=batch,
        preview=session.get('board_result_import_preview')
        if session.get('board_result_import_preview', {}).get('batch_id') == batch_id
        else None,
    )


@documents_bp.route('/board-marksheets/<int:batch_id>/distribution')
@login_required(['IT_Admin', 'FA', 'Principal'])
def board_distribution_register(batch_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    batch = query(
        """SELECT * FROM board_marksheet_batches
           WHERE id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    if not batch:
        abort(404)
    grade_ids = _grade_ids_for_level(school_id, batch['class_level'])
    if not grade_ids:
        items = []
    else:
        placeholders = ', '.join(['%s'] * len(grade_ids))
        items = query(
        f"""SELECT s.id AS student_id, s.name AS student_name,
                   s.student_system_id, s.gr_number, s.roll_number,
                   sec.name AS section_name, g.name AS grade_name,
                   candidate.external_roll_number, item.*
            FROM students s
            JOIN sections sec ON sec.id = s.section_id
            JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
            LEFT JOIN board_result_publications publication
              ON publication.batch_id = %s AND publication.school_id = s.school_id
            LEFT JOIN board_result_candidates candidate
              ON candidate.publication_id = publication.id
             AND candidate.student_id = s.id
             AND candidate.school_id = s.school_id
            LEFT JOIN board_document_items item
              ON item.batch_id = %s AND item.student_id = s.id
             AND item.school_id = s.school_id
            WHERE s.school_id = %s
              AND g.id IN ({placeholders})
            ORDER BY sec.name, s.roll_number, s.name""",
        (batch_id, batch_id, school_id, *grade_ids),
        fetch=True
    ) or []
    return render_template(
        'documents/board_distribution_register.html',
        batch=batch,
        items=items,
    )


@documents_bp.route('/board-marksheets/<int:batch_id>/collect', methods=['POST'])
@login_required(['IT_Admin', 'FA', 'Principal'])
def record_marksheet_collection(batch_id):
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    student_id = request.form.get('student_id', type=int)
    batch = query(
        """SELECT id, class_level, total_marksheets,
                  document_type, storage_location
           FROM board_marksheet_batches
           WHERE id = %s AND school_id = %s""",
        (batch_id, school_id),
        fetch_one=True
    )
    grade_ids = _grade_ids_for_level(school_id, batch['class_level']) if batch else []
    grade_placeholders = ', '.join(['%s'] * len(grade_ids))
    student = query(
        f"""SELECT s.id FROM students s
            JOIN sections sec ON sec.id = s.section_id
            JOIN grades g ON g.id = sec.grade_id AND g.school_id = s.school_id
            WHERE s.id = %s AND s.school_id = %s
              AND g.id IN ({grade_placeholders})""",
        (student_id, school_id, *grade_ids),
        fetch_one=True
    ) if student_id and grade_ids else None
    if not batch or not student:
        abort(404)
    recipient_type = request.form.get('recipient_type', '').strip()
    recipient_name = request.form.get('recipient_name', '').strip()
    recipient_cnic = request.form.get('recipient_cnic', '').strip()
    recipient_contact = request.form.get('recipient_contact', '').strip()
    clerk_verified = request.form.get('clerk_verified') == 'yes'
    signature_upload = request.files.get('signature_file')
    signature_file_path = None
    if signature_upload and signature_upload.filename:
        try:
            signature_filename = save_validated_upload(
                signature_upload,
                Path(current_app.config.get(
                    'PRIVATE_DOCUMENTS_FOLDER',
                    os.path.join(current_app.instance_path, 'student_documents')
                )) / 'custody_signatures',
                {'pdf', 'png', 'jpg', 'jpeg'},
                Config.MAX_CONTENT_LENGTH,
            )
            signature_file_path = f'private/custody_signatures/{signature_filename}'
        except UploadValidationError as error:
            flash(str(error), 'danger')
            return redirect(url_for(
                'documents.board_marksheet_batch',
                batch_id=batch_id,
                search=request.form.get('search', '').strip(),
                student_page=request.form.get('student_page', 1, type=int),
            ))
        except OSError:
            current_app.logger.exception(
                'Unable to store a board document handover signature.'
            )
            abort(500)
    if not recipient_type:
        recipient_type = 'Student'
    if not recipient_name:
        recipient_name = 'Office-verified distribution'
    if recipient_type not in {
        'Student',
        'Guardian',
        'Authorized Proxy',
        'Self-Signed / Admin Verified',
    } or not recipient_name or len(recipient_name) > 120:
        flash('Enter the recipient type and recipient name.', 'danger')
        return redirect(url_for(
            'documents.board_marksheet_batch',
            batch_id=batch_id,
            search=request.form.get('search', '').strip(),
            student_page=request.form.get('student_page', 1, type=int),
        ))

    saved = transaction(
        [
            (
                """UPDATE board_marksheet_batches
                   SET collected_count = collected_count + 1
                   WHERE id = %s AND school_id = %s
                     AND collected_count < total_marksheets""",
                (batch_id, school_id),
            ),
            (
                """INSERT INTO board_marksheet_receipts
                   (school_id, batch_id, student_id, received_by_user_id,
                    received_by_name, received_by_role)
                   VALUES (%s, %s, %s, %s, %s, %s)""",
                (
                    school_id, batch_id, student_id, session['user_id'],
                    session.get('username') or 'Staff', session.get('user_type') or 'Staff',
                ),
            ),
            (
                """INSERT INTO board_document_items
                   (school_id, batch_id, student_id, board_roll_number,
                    document_type, document_status, storage_location,
                    received_at, issued_at, recipient_type, recipient_name,
                    recipient_cnic, recipient_contact, clerk_verified,
                    signature_file_path, issued_by_user_id, issued_by_name)
                   SELECT %s, %s, %s,
                          COALESCE(candidate.external_roll_number, s.roll_number),
                          %s, 'Issued / Handed Over', %s, NOW(), NOW(),
                          %s, %s, %s, %s, %s, %s, %s, %s
                   FROM students s
                   LEFT JOIN board_result_publications publication
                     ON publication.batch_id = %s AND publication.school_id = s.school_id
                   LEFT JOIN board_result_candidates candidate
                     ON candidate.publication_id = publication.id
                    AND candidate.student_id = s.id
                    AND candidate.school_id = s.school_id
                   WHERE s.id = %s AND s.school_id = %s
                   ON DUPLICATE KEY UPDATE
                     document_status = VALUES(document_status),
                     received_at = VALUES(received_at),
                     issued_at = VALUES(issued_at),
                     recipient_type = VALUES(recipient_type),
                     recipient_name = VALUES(recipient_name),
                     recipient_cnic = VALUES(recipient_cnic),
                     recipient_contact = VALUES(recipient_contact),
                     clerk_verified = VALUES(clerk_verified),
                      signature_file_path = COALESCE(VALUES(signature_file_path), board_document_items.signature_file_path),
                     issued_by_user_id = VALUES(issued_by_user_id),
                     issued_by_name = VALUES(issued_by_name),
                     updated_at = NOW()""",
                (
                    school_id, batch_id, student_id,
                    batch.get('document_type') or 'DMC',
                    batch.get('storage_location'),
                    recipient_type, recipient_name, recipient_cnic or None,
                    recipient_contact or None, 1 if clerk_verified else 0,
                    signature_file_path,
                    session['user_id'], session.get('username') or 'Staff',
                    batch_id, student_id, school_id,
                ),
            ),
        ],
        require_affected_rows=True
    )
    if not saved:
        flash('Collection was not recorded. This student may already have collected a marksheet, or the batch has no marksheets remaining.', 'danger')
    else:
        flash('Student collection recorded with your account, active role, and current time.', 'success')
    if request.form.get('return_to') == 'student-profile':
        return redirect(url_for(
            'documents.student_profile',
            student_id=student_id,
            tab='certificates'
        ))
    return redirect(url_for(
        'documents.board_marksheet_batch',
        batch_id=batch_id,
        search=request.form.get('search', '').strip(),
        student_page=request.form.get('student_page', 1, type=int),
    ))


# ---------------------------------------------------------------------------
# 6. Official Student Certificate Generator (Bonafide, Character, Transfer)
# ---------------------------------------------------------------------------
CERTIFICATE_TYPES = [
    'Bonafide', 'Character', 'Transfer', 'Leaving',
    'Suspension', 'Admission', 'Pass',
]
DETAIL_CERTIFICATE_TYPES = {'Suspension', 'Admission', 'Pass'}


@documents_bp.route('/certificate/<int:student_id>', methods=['GET', 'POST'])
@login_required(['IT_Admin', 'FA', 'Principal', 'Student'])
def certificate(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)

    cert_type = request.args.get('type', 'Bonafide').strip().capitalize()
    if cert_type not in CERTIFICATE_TYPES:
        cert_type = 'Bonafide'
    is_staff = session.get('user_type') in DOCUMENT_STAFF_ROLES
    if cert_type in DETAIL_CERTIFICATE_TYPES and not is_staff:
        abort(403)

    if cert_type in DETAIL_CERTIFICATE_TYPES and request.method == 'GET':
        return render_template(
            'documents/certificate_issue.html',
            student=student,
            cert_type=cert_type,
            form_data={},
        )

    reason = request.form.get('reason', '').strip() if request.method == 'POST' else request.args.get(
        'reason', 'Official Purposes and Records'
    ).strip()
    effective_date = None
    academic_session = request.form.get('academic_session', '').strip() if request.method == 'POST' else ''
    result_details = request.form.get('result_details', '').strip() if request.method == 'POST' else ''

    if cert_type in DETAIL_CERTIFICATE_TYPES:
        if cert_type == 'Suspension':
            try:
                effective_date = date.fromisoformat(request.form.get('effective_date', '').strip())
            except ValueError:
                effective_date = None
            if not reason or len(reason) > 255 or not effective_date:
                flash('Enter the suspension reason and a valid effective date.', 'danger')
                return render_template(
                    'documents/certificate_issue.html',
                    student=student,
                    cert_type=cert_type,
                    form_data=request.form,
                ), 400
        elif cert_type == 'Admission':
            reason = reason or 'Admission confirmation'
            if (
                len(reason) > 255
                or len(academic_session) > 20
                or (academic_session and not re.fullmatch(r'\d{4}(?:-\d{2,4})?', academic_session))
            ):
                flash('Check the admission letter details.', 'danger')
                return render_template(
                    'documents/certificate_issue.html',
                    student=student,
                    cert_type=cert_type,
                    form_data=request.form,
                ), 400
        elif (
            not re.fullmatch(r'\d{4}(?:-\d{2,4})?', academic_session)
            or not result_details
            or len(result_details) > 255
            or request.form.get('verified_result') != 'yes'
        ):
            flash('For a pass certificate, enter the session and result/class passed, and confirm the result was checked against an official record.', 'danger')
            return render_template(
                'documents/certificate_issue.html',
                student=student,
                cert_type=cert_type,
                form_data=request.form,
            ), 400

    att_row = query(
        """SELECT COUNT(*) as total,
                  SUM(CASE WHEN status = 'Present' THEN 1 ELSE 0 END) as present
           FROM attendance WHERE student_id = %s""",
        (student_id,),
        fetch_one=True
    ) or {}
    total_att = int(att_row.get('total') or 0)
    present_att = int(att_row.get('present') or 0)
    attendance_pct = _safe_percentage(present_att, total_att) if total_att > 0 else 100.0

    if cert_type in DETAIL_CERTIFICATE_TYPES:
        cert_number = (
            f"SS-{date.today().year}-{cert_type[:3].upper()}-"
            f"{student['id']:04d}-{secrets.token_hex(3).upper()}"
        )
        issued_date = date.today()
        inserted_id = query(
            """INSERT INTO student_certificates
               (certificate_number, student_id, certificate_type, reason,
                effective_date, academic_session, result_details,
                issued_date, issued_by)
               VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)""",
            (
                cert_number, student_id, cert_type, reason or None,
                effective_date, academic_session or None, result_details or None,
                issued_date, session['user_id'],
            )
        )
        if not inserted_id:
            flash('The document could not be issued. Please try again or contact the administrator.', 'danger')
            return redirect(url_for('documents.index'))
    else:
        existing_cert = query(
            """SELECT * FROM student_certificates
               WHERE student_id = %s AND certificate_type = %s
               ORDER BY id DESC LIMIT 1""",
            (student_id, cert_type),
            fetch_one=True
        )
        if existing_cert:
            cert_number = existing_cert['certificate_number']
            issued_date = existing_cert['issued_date']
        else:
            year = date.today().year
            cert_number = f"SS-{year}-{cert_type[:3].upper()}-{student['id']:04d}"
            issued_date = date.today()
            if is_staff:
                query(
                    """INSERT INTO student_certificates
                       (certificate_number, student_id, certificate_type, reason, issued_date, issued_by)
                       VALUES (%s, %s, %s, %s, %s, %s)
                       ON DUPLICATE KEY UPDATE reason = VALUES(reason)""",
                    (cert_number, student_id, cert_type, reason, issued_date, session.get('user_id'))
                )

    verification_url = f"{request.url_root.rstrip('/')}/verify/certificate/{cert_number}"

    return render_template(
        'print/certificate.html',
        student=student,
        cert_type=cert_type,
        cert_number=cert_number,
        issued_date=issued_date,
        reason=reason,
        effective_date=effective_date,
        academic_session=academic_session,
        result_details=result_details,
        attendance_pct=attendance_pct,
        verification_url=verification_url
    )


# ---------------------------------------------------------------------------
# 7. Class Monthly Attendance Register (Master Sheet 1-31 Matrix)
# ---------------------------------------------------------------------------
@documents_bp.route('/attendance-register')
@login_required(['IT_Admin', 'FA', 'Principal', 'Teacher'])
def attendance_register():
    raw_month = request.args.get('month', '')
    display_month, month_key, _ = _resolve_month(raw_month)
    section_id = request.args.get('section_id', type=int)

    sections = query(
        """SELECT sec.id, sec.name as section_name, g.id as grade_id, g.name as grade_name
           FROM sections sec
           JOIN grades g ON sec.grade_id = g.id
           ORDER BY g.id, sec.name""",
        fetch=True
    ) or []

    if not section_id and sections:
        section_id = sections[0]['id']

    selected_section = next((s for s in sections if s['id'] == section_id), None)

    try:
        year = int(month_key[:4])
        month = int(month_key[5:7])
    except (ValueError, IndexError):
        today = date.today()
        year, month = today.year, today.month
    num_days = monthrange(year, month)[1]
    days_range = list(range(1, num_days + 1))

    students = query(
        """SELECT id, name, roll_number, student_system_id
           FROM students
           WHERE section_id = %s AND status = 'Active'
           ORDER BY roll_number, name""",
        (section_id,),
        fetch=True
    ) or []

    start_date = f"{month_key}-01"
    end_date = f"{month_key}-{num_days:02d}"
    records = query(
        """SELECT student_id, DAY(date) as day_num, status
           FROM attendance
           WHERE section_id = %s AND date >= %s AND date <= %s""",
        (section_id, start_date, end_date),
        fetch=True
    ) or []

    att_map = {}
    for r in records:
        att_map.setdefault(r['student_id'], {})[r['day_num']] = r['status']

    matrix_rows = []
    total_p_all = 0
    total_marked_all = 0
    for stu in students:
        s_id = stu['id']
        daily = {}
        p_count = 0
        a_count = 0
        l_count = 0
        v_count = 0
        for day in days_range:
            st = att_map.get(s_id, {}).get(day)
            daily[day] = st
            if st == 'Present':
                p_count += 1
            elif st == 'Absent':
                a_count += 1
            elif st == 'Late':
                l_count += 1
            elif st == 'Leave':
                v_count += 1

        marked_total = p_count + a_count + l_count + v_count
        pct = round((p_count / marked_total * 100), 1) if marked_total > 0 else 0.0
        total_p_all += p_count
        total_marked_all += marked_total

        matrix_rows.append({
            'student': stu,
            'daily': daily,
            'present': p_count,
            'absent': a_count,
            'late': l_count,
            'leave': v_count,
            'total_marked': marked_total,
            'percentage': pct
        })

    overall_pct = round((total_p_all / total_marked_all * 100), 1) if total_marked_all > 0 else 0.0

    return render_template(
        'documents/attendance_register.html',
        sections=sections,
        section_id=section_id,
        selected_section=selected_section,
        selected_month=display_month,
        month_key=month_key,
        days_range=days_range,
        num_days=num_days,
        matrix_rows=matrix_rows,
        overall_pct=overall_pct
    )


# ---------------------------------------------------------------------------
# 8. Student Conduct & Commendation Logs
# ---------------------------------------------------------------------------
@documents_bp.route('/student/<int:student_id>/conduct')
@login_required()
def student_conduct(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)

    logs = query(
        """SELECT l.*, u.username as recorded_by_name, u.user_type as recorded_by_role
           FROM student_conduct_logs l
           JOIN users u ON l.recorded_by = u.id
           WHERE l.student_id = %s
           ORDER BY l.incident_date DESC, l.created_at DESC""",
        (student_id,),
        fetch=True
    ) or []

    is_staff = session.get('user_type') in {'IT_Admin', 'FA', 'Principal', 'Teacher'}

    return render_template(
        'documents/student_conduct.html',
        student=student,
        logs=logs,
        is_staff=is_staff
    )


@documents_bp.route('/student/<int:student_id>/conduct/add', methods=['POST'])
@login_required(['IT_Admin', 'FA', 'Principal', 'Teacher'])
def add_student_conduct(student_id):
    student = _load_student(student_id)
    if not student:
        abort(404)
    if not _can_view_student(student):
        abort(403)
    title = request.form.get('title', '').strip()
    description = request.form.get('description', '').strip()
    log_type = request.form.get('log_type', 'Commendation').strip()
    incident_date = request.form.get('incident_date') or date.today().isoformat()

    if not title or not description:
        flash('Title and description are required.', 'danger')
        return redirect(url_for('documents.student_conduct', student_id=student_id))

    valid_types = {'Commendation', 'Achievement', 'Discipline_Warning', 'Attendance_Notice'}
    if log_type not in valid_types:
        log_type = 'Commendation'

    query(
        """INSERT INTO student_conduct_logs
           (student_id, recorded_by, log_type, title, description, incident_date)
           VALUES (%s, %s, %s, %s, %s, %s)""",
        (student_id, session['user_id'], log_type, title, description, incident_date)
    )

    flash('Student conduct record logged successfully.', 'success')
    return redirect(url_for('documents.student_conduct', student_id=student_id))


# ---------------------------------------------------------------------------
# 9. Official Certificate Public Verification
# ---------------------------------------------------------------------------
@documents_bp.route('/verify/certificate/<path:cert_number>')
@documents_bp.route('/verify/certificate')
def verify_certificate(cert_number=None):
    """Public verification portal for official certificates.

    No authentication required, allowing prospective institutions, universities,
    employers, and embassies to verify the authenticity of student credentials.
    """
    lookup_code = cert_number or request.args.get('cert_number', '').strip()

    cert_data = None
    if lookup_code:
        cert_data = query(
            """SELECT c.*,
                      s.name as student_name, s.student_system_id, s.father_name,
                      s.roll_number, s.dob, s.admission_date, s.status as student_status,
                      g.name as grade_name, sec.name as section_name,
                      u.username as issued_by_name, u.user_type as issued_by_role
               FROM student_certificates c
               JOIN students s ON c.student_id = s.id
               LEFT JOIN sections sec ON s.section_id = sec.id
               LEFT JOIN grades g ON sec.grade_id = g.id
               LEFT JOIN users u ON c.issued_by = u.id
               WHERE c.certificate_number = %s""",
            (lookup_code,),
            fetch_one=True
        )

    return render_template(
        'print/certificate_verify.html',
        cert=cert_data,
        lookup_code=lookup_code,
        verified=(cert_data is not None),
        staff_view=session.get('user_type') == 'IT_Admin'
    )


# ---------------------------------------------------------------------------
# 10. Class Academic Performance Analytics & Gradebook Insights
# ---------------------------------------------------------------------------
@documents_bp.route('/academic-analytics')
@login_required(['Principal', 'Teacher'])
def academic_analytics():
    """Aggregated academic performance analytics and gradebook distribution."""
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    grade_id = request.args.get('grade_id', type=int)
    section_id = request.args.get('section_id', type=int)
    subject_id = request.args.get('subject_id', type=int)
    exam_type = request.args.get('exam_type', '').strip()

    user_type = session.get('user_type')
    teacher_id = None
    if user_type == 'Teacher':
        teacher = query("SELECT id FROM teachers WHERE user_id = %s AND school_id = %s", (session['user_id'], school_id), fetch_one=True)
        if teacher:
            teacher_id = teacher['id']
        else:
            abort(403)

    # Load available grades
    grades = query("SELECT id, name FROM grades WHERE school_id = %s ORDER BY name", (school_id,), fetch=True) or []
    if not grade_id and grades:
        grade_id = grades[0]['id']
    if grade_id and not any(g['id'] == grade_id for g in grades):
        abort(404)

    # Load sections for selected grade
    sections = query("SELECT id, name FROM sections WHERE grade_id = %s ORDER BY name", (grade_id,), fetch=True) or []
    if not section_id and sections:
        section_id = sections[0]['id']
    if section_id and not any(s['id'] == section_id for s in sections):
        abort(404)

    # Load subjects for selected grade
    if teacher_id:
        subjects = query(
            """SELECT DISTINCT sub.id, sub.subject_name
               FROM subjects sub
               JOIN subject_teachers st ON sub.id = st.subject_id
                WHERE sub.grade_id = %s AND st.teacher_id = %s AND st.section_id = %s
               ORDER BY sub.subject_name""",
            (grade_id, teacher_id, section_id),
            fetch=True
        ) or []
    else:
        subjects = query(
            "SELECT id, subject_name FROM subjects WHERE grade_id = %s ORDER BY subject_name",
            (grade_id,),
            fetch=True
        ) or []

    if not subject_id and subjects:
        subject_id = subjects[0]['id']
    if subject_id and not any(s['id'] == subject_id for s in subjects):
        abort(404)

    # Query student results for this filter
    sql = """
        SELECT r.*,
               s.id as student_id, s.name as student_name, s.roll_number, s.student_system_id,
               s.parent_contact, sub.subject_name
        FROM results r
        JOIN students s ON r.student_id = s.id
        JOIN subjects sub ON r.subject_id = sub.id
        JOIN grades result_grade ON result_grade.id = sub.grade_id AND result_grade.school_id = s.school_id
        JOIN sections result_section ON result_section.id = s.section_id AND result_section.grade_id = result_grade.id
        WHERE s.section_id = %s AND r.subject_id = %s AND s.school_id = %s
    """
    params = [section_id, subject_id, school_id]

    if exam_type:
        sql += " AND r.exam_type = %s"
        params.append(exam_type)

    sql += " ORDER BY r.marks_obtained DESC, s.roll_number ASC"

    records = query(sql, tuple(params), fetch=True) or []

    total_candidates = len(records)
    class_average = 0.0
    highest_mark = 0.0
    lowest_mark = 0.0
    pass_count = 0
    fail_count = 0

    grade_counts = {'A+': 0, 'A': 0, 'B': 0, 'C': 0, 'D': 0, 'F': 0}
    at_risk_students = []

    if total_candidates > 0:
        total_pct = 0.0
        pct_list = []
        for r in records:
            obtained = float(r['marks_obtained'] or 0)
            total = float(r['total_marks'] or 100)
            pct = round((obtained / total) * 100, 1) if total > 0 else 0.0
            r['percentage'] = pct
            pct_list.append(pct)
            total_pct += pct

            # Categorize grade
            g = _grade_for(pct)
            r['calculated_grade'] = g
            grade_counts[g] = grade_counts.get(g, 0) + 1

            if pct >= PASS_MARK_PERCENTAGE:
                r['status'] = 'Pass'
                pass_count += 1
            else:
                r['status'] = 'Fail'
                fail_count += 1
                at_risk_students.append(r)

        class_average = round(total_pct / total_candidates, 1)
        highest_mark = max(pct_list) if pct_list else 0.0
        lowest_mark = min(pct_list) if pct_list else 0.0

    pass_rate = round((pass_count / total_candidates * 100), 1) if total_candidates > 0 else 0.0

    selected_grade = next((g for g in grades if g['id'] == grade_id), None)
    selected_section = next((s for s in sections if s['id'] == section_id), None)
    selected_subject = next((sub for sub in subjects if sub['id'] == subject_id), None)

    return render_template(
        'analytics/academic.html',
        grades=grades,
        sections=sections,
        subjects=subjects,
        grade_id=grade_id,
        section_id=section_id,
        subject_id=subject_id,
        exam_type=exam_type,
        selected_grade=selected_grade,
        selected_section=selected_section,
        selected_subject=selected_subject,
        records=records,
        total_candidates=total_candidates,
        class_average=class_average,
        highest_mark=highest_mark,
        lowest_mark=lowest_mark,
        pass_count=pass_count,
        fail_count=fail_count,
        pass_rate=pass_rate,
        grade_counts=grade_counts,
        at_risk_students=at_risk_students
    )


# ---------------------------------------------------------------------------
# 11. Centralized Parent & Guardian Communication Hub
# ---------------------------------------------------------------------------
@documents_bp.route('/parent-communication')
@login_required(['IT_Admin', 'Principal', 'Teacher'])
def parent_communication():
    """Unified communication hub for parents and guardians."""
    school_id = session.get('school_id')
    if school_id is None:
        abort(403)
    grade_id = request.args.get('grade_id', type=int)
    section_id = request.args.get('section_id', type=int)
    search_q = request.args.get('q', '').strip()

    grades = query("SELECT id, name FROM grades WHERE school_id = %s ORDER BY name",
                   (school_id,), fetch=True) or []
    if not grade_id and grades:
        grade_id = grades[0]['id']

    sections = query("""SELECT sec.id, sec.name FROM sections sec
                     JOIN grades g ON g.id = sec.grade_id
                     WHERE g.school_id = %s AND g.id = %s ORDER BY sec.name""",
                     (school_id, grade_id), fetch=True) or []
    if not section_id and sections:
        section_id = sections[0]['id']

    sql = """
        SELECT s.*,
               g.name as grade_name, sec.name as section_name,
               COALESCE(att.total_records, 0) as att_total,
               COALESCE(att.present_records, 0) as att_present,
               att.attendance_pct,
               fee.status as fee_status
        FROM students s
        LEFT JOIN sections sec ON s.section_id = sec.id
        LEFT JOIN grades g ON sec.grade_id = g.id
        LEFT JOIN (
            SELECT student_id,
                   COUNT(*) as total_records,
                   SUM(CASE WHEN status = 'Present' THEN 1 ELSE 0 END) as present_records,
                   ROUND(SUM(CASE WHEN status = 'Present' THEN 1 ELSE 0 END) / COUNT(*) * 100, 1) as attendance_pct
            FROM attendance
            GROUP BY student_id
        ) att ON att.student_id = s.id
        LEFT JOIN student_fees fee ON fee.id = (
            SELECT MAX(f.id) FROM student_fees f WHERE f.student_id = s.id
        )
        WHERE s.school_id = %s AND g.school_id = s.school_id AND g.id = %s
          AND s.section_id = %s AND s.status = 'Active'
    """
    params = [school_id, grade_id, section_id]

    if search_q:
        sql += " AND (s.name LIKE %s OR s.roll_number LIKE %s OR s.father_name LIKE %s)"
        pattern = f"%{search_q}%"
        params.extend([pattern, pattern, pattern])

    sql += " ORDER BY s.roll_number ASC, s.name ASC"

    students = query(sql, tuple(params), fetch=True) or []

    # Pre-generate communication links for each student
    today_str = date.today().strftime('%b %d, %Y')
    for stu in students:
        phone = stu.get('parent_contact') or stu.get('emergency_contact_phone') or ''
        name = stu['name']
        att_pct = stu.get('attendance_pct') or 0.0

        # Template messages
        msg_absent = f"Dear Guardian of {name}, this is an official update from SchoolSync Academy that your child was marked ABSENT today ({today_str}). Please contact the school office if this was unexpected."
        msg_fee = f"Dear Guardian of {name}, this is a gentle reminder that school fee dues for the current term remain pending. Kindly clear the outstanding challan to prevent late fees."
        msg_commendation = f"Congratulations! We are delighted to inform you that {name} has demonstrated excellent academic performance and exemplary conduct this month at SchoolSync Academy."
        msg_att_warning = f"URGENT ATTENDANCE ALERT: {name}'s attendance has fallen to {att_pct}%. Immediate improvement is required to fulfill the mandatory 75% examination eligibility criteria."

        stu['link_absent'] = build_whatsapp_link(phone, msg_absent)
        stu['link_fee'] = build_whatsapp_link(phone, msg_fee)
        stu['link_commendation'] = build_whatsapp_link(phone, msg_commendation)
        stu['link_att_warning'] = build_whatsapp_link(phone, msg_att_warning)

    selected_grade = next((g for g in grades if g['id'] == grade_id), None)
    selected_section = next((s for s in sections if s['id'] == section_id), None)

    return render_template(
        'communication/parents.html',
        grades=grades,
        sections=sections,
        grade_id=grade_id,
        section_id=section_id,
        selected_grade=selected_grade,
        selected_section=selected_section,
        search_q=search_q,
        students=students,
        today=date.today()
    )
