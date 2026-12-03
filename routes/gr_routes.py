from flask import Blueprint, current_app, request, redirect, url_for, flash, session, abort, send_file
from utils.mobile_responses import render_template
from datetime import datetime, date
from database.connection import query
from routes.auth_routes import login_required
from routes.academic_helpers import (
    CLASS_11_12_STREAMS,
    SSC_STREAMS,
    KG_TO_8_STREAM,
    grade_level_from_name,
)
import os
from pathlib import Path
from config import Config
from security.file_uploads import UploadValidationError, save_validated_upload

gr_bp = Blueprint('gr', __name__, url_prefix='/admin/enrollment')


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


@gr_bp.route('/dashboard')
@login_required(['IT_Admin'])
def dashboard():
    school_id = session['school_id']
    students = query(
        """SELECT s.*, sec.name as section_name, g.name as grade_name,
              (SELECT COUNT(*) FROM document_verification dv WHERE dv.student_id = s.id) as doc_count,
              (SELECT COUNT(*) FROM document_verification dv WHERE dv.student_id = s.id AND dv.verification_status = 'Verified') as verified_count
           FROM students s
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           WHERE s.school_id = %s
           ORDER BY g.name, sec.name, s.roll_number""",
        (school_id,),
        fetch=True
    )
    
    return render_template('gr_office/dashboard.html', students=students)

@gr_bp.route('/register', methods=['GET', 'POST'])
@login_required(['IT_Admin'])
def register():
    school_id = session['school_id']
    sections = query(
        """SELECT s.*, g.name as grade_name 
           FROM sections s 
           JOIN grades g ON s.grade_id = g.id 
           WHERE g.school_id = %s
           ORDER BY g.name, s.name""",
        (school_id,),
        fetch=True
    )
    
    if request.method == 'POST':
        name = request.form.get('name', '').strip()
        father_name = request.form.get('father_name', '').strip()
        section_id = request.form.get('section_id')
        roll_number = request.form.get('roll_number', '').strip()
        gr_number = request.form.get('gr_number', '').strip() or None
        admission_number = request.form.get('admission_number', '').strip() or None
        academic_stream = request.form.get('academic_stream', '').strip() or None
        dob = request.form.get('dob')
        gender = request.form.get('gender')
        address = request.form.get('address', '').strip()
        parent_contact = request.form.get('parent_contact', '').strip()
        admission_date = request.form.get('admission_date') or date.today().isoformat()
        
        blood_group = request.form.get('blood_group', '').strip() or None
        emergency_contact_name = request.form.get('emergency_contact_name', '').strip() or None
        emergency_contact_phone = request.form.get('emergency_contact_phone', '').strip() or None
        emergency_relation = request.form.get('emergency_relation', '').strip() or None
        medical_notes = request.form.get('medical_notes', '').strip() or None
        
        if not all([name, father_name, section_id, roll_number, dob, gender]):
            flash('All required fields must be filled.', 'danger')
            return redirect(url_for('gr.register'))
        
        # Check roll number unique in section
        section = query(
            """SELECT sec.id, g.name AS grade_name FROM sections sec
               JOIN grades g ON g.id = sec.grade_id
               WHERE sec.id = %s AND g.school_id = %s""",
            (section_id, school_id), fetch_one=True
        )
        if not section:
            flash('Choose a valid section.', 'danger')
            return redirect(url_for('gr.register'))
        grade_level = grade_level_from_name(section.get('grade_name'))
        if grade_level is not None and grade_level <= 8:
            academic_stream = KG_TO_8_STREAM
        elif grade_level in {9, 10} and academic_stream not in SSC_STREAMS:
            flash('Choose a valid SSC stream for a class 9 or 10 student.', 'danger')
            return redirect(url_for('gr.register'))
        elif grade_level in {11, 12} and academic_stream not in CLASS_11_12_STREAMS:
            flash('Choose a valid HSSC stream for a class 11 or 12 student.', 'danger')
            return redirect(url_for('gr.register'))
        if query(
            """SELECT s.id FROM students s
               JOIN sections sec ON sec.id = s.section_id
               JOIN grades g ON g.id = sec.grade_id
               WHERE s.section_id = %s AND s.roll_number = %s AND g.school_id = %s""",
            (section_id, roll_number, school_id), fetch_one=True
        ):
            flash('Roll number already exists in this section.', 'danger')
            return redirect(url_for('gr.register'))
        if gr_number and query(
            "SELECT id FROM students WHERE school_id = %s AND gr_number = %s",
            (school_id, gr_number),
            fetch_one=True
        ):
            flash('GR Number already exists in this school.', 'danger')
            return redirect(url_for('gr.register'))
        if admission_number and query(
            "SELECT id FROM students WHERE school_id = %s AND admission_number = %s",
            (school_id, admission_number),
            fetch_one=True
        ):
            flash('Admission Number already exists in this school.', 'danger')
            return redirect(url_for('gr.register'))
        
        # Auto-generate student_system_id
        year = datetime.now().year
        last_student = query(
            "SELECT id FROM students WHERE school_id = %s ORDER BY id DESC LIMIT 1",
            (school_id,), fetch_one=True
        )
        next_id = (last_student['id'] + 1) if last_student else 1
        student_system_id = f"SS-{year}-{next_id:04d}"
        
        student_id = query(
            """INSERT INTO students (school_id, student_system_id, gr_number, admission_number,
                                    name, father_name, section_id, roll_number, academic_stream,
                                    dob, gender, blood_group, address, parent_contact, 
                                    emergency_contact_name, emergency_contact_phone, emergency_relation, medical_notes,
                                    admission_date, status, verification_status)
               VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, 'PendingLogin', 'Pending')""",
            (school_id, student_system_id, gr_number, admission_number,
             name, father_name, section_id, roll_number, academic_stream,
             dob, gender, blood_group, address, parent_contact,
             emergency_contact_name, emergency_contact_phone, emergency_relation, medical_notes, admission_date)
        )
        
        if student_id:
            # Notify IT Admin
            admin_users = query(
                """SELECT u.id AS user_id FROM users u
                   WHERE u.school_id = %s
                     AND (u.user_type = 'IT_Admin' OR EXISTS (
                         SELECT 1 FROM user_roles ur
                         WHERE ur.user_id = u.id AND ur.school_id = u.school_id
                           AND ur.user_type = 'IT_Admin'
                     ))""",
                (school_id,),
                fetch=True
            )
            for admin in admin_users:
                _notify_school_user(
                    admin['user_id'], f'New student enrolled: {name} ({student_system_id}). Create login account.',
                    'info', url_for('admin.users'), school_id
                )
            
            flash(f'Student registered successfully. System ID: {student_system_id}', 'success')
            _log_school_activity(
                session['user_id'], 'REGISTER_STUDENT',
                f'Registered student {name} with ID {student_system_id}', school_id
            )
        else:
            flash('Failed to register student.', 'danger')
        
        return redirect(url_for('gr.dashboard'))
    
    return render_template('gr_office/register.html', sections=sections, mode='register')

@gr_bp.route('/verify/<int:student_id>', methods=['GET', 'POST'])
@login_required(['IT_Admin'])
def verify(student_id):
    school_id = session['school_id']
    student = query(
        """SELECT s.*, sec.name as section_name, g.name as grade_name
           FROM students s
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           WHERE s.id = %s AND s.school_id = %s""",
        (student_id, school_id),
        fetch_one=True
    )
    
    if not student:
        flash('Student not found.', 'danger')
        return redirect(url_for('gr.dashboard'))
    
    if request.method == 'POST':
        action = request.form.get('action')
        
        if action == 'upload_doc':
            doc_type = request.form.get('document_type')
            file = request.files.get('document')
            remarks = request.form.get('remarks', '')
            allowed_doc_types = {'Birth Certificate', 'Previous School Record', 'ID Proof', 'Address Proof', 'Other'}
            if doc_type not in allowed_doc_types:
                flash('Choose a valid document type.', 'danger')
                return redirect(url_for('gr.verify', student_id=student_id))
            if not file or not file.filename:
                flash('Choose a document file to upload.', 'danger')
                return redirect(url_for('gr.verify', student_id=student_id))

            private_folder = current_app.config.get(
                'PRIVATE_DOCUMENTS_FOLDER',
                os.path.join(current_app.instance_path, 'student_documents')
            )
            try:
                filename = save_validated_upload(
                    file,
                    private_folder,
                    {'pdf', 'docx', 'png', 'jpg', 'jpeg'},
                    Config.MAX_CONTENT_LENGTH
                )
            except UploadValidationError as error:
                flash(str(error), 'danger')
                return redirect(url_for('gr.verify', student_id=student_id))
            except OSError:
                current_app.logger.exception('Unable to store student document for student %s', student_id)
                abort(500)

            file_path = f'private/student_documents/{filename}'
            document_id = query(
                        """INSERT INTO document_verification (student_id, document_type, document_path, verification_status, verified_by_gr_id, verified_date, remarks)
                           SELECT s.id, %s, %s, 'Pending', %s, NOW(), %s
                           FROM students s WHERE s.id = %s AND s.school_id = %s""",
                        (doc_type, file_path, None, remarks, student_id, school_id)
            )
            if document_id:
                flash('Document uploaded.', 'success')
                _log_school_activity(
                    session['user_id'],
                    'UPLOAD_STUDENT_DOCUMENT',
                    f'Uploaded {doc_type} for student {student_id}',
                    school_id
                )
            else:
                current_app.logger.error(
                    'Document metadata insert failed for student %s; retained uploaded file %s',
                    student_id,
                    filename
                )
                flash('Document metadata could not be saved. The file was retained for safety.', 'danger')
                
        elif action == 'verify_doc':
            doc_id = request.form.get('doc_id', type=int)
            if not doc_id:
                flash('Document not found.', 'danger')
                return redirect(url_for('gr.verify', student_id=student_id))
            updated = query(
                """UPDATE document_verification dv
                   SET verification_status = 'Verified', verified_by_gr_id = %s, verified_date = NOW()
                   WHERE dv.id = %s AND dv.student_id = %s
                     AND EXISTS (SELECT 1 FROM students s
                                 WHERE s.id = dv.student_id AND s.school_id = %s)""",
                (None, doc_id, student_id, school_id)
            )
            if updated:
                _log_school_activity(
                    session['user_id'],
                    'VERIFY_STUDENT_DOCUMENT',
                    f'Verified document {doc_id} for student {student_id}',
                    school_id
                )
                flash('Document verified.', 'success')
            else:
                flash('Document could not be verified.', 'danger')
            
        elif action == 'verify_student':
            # Check all docs verified
            pending_docs = query(
                """SELECT COUNT(*) as count FROM document_verification dv
                   JOIN students s ON s.id = dv.student_id
                   WHERE s.id = %s AND s.school_id = %s
                     AND dv.verification_status != 'Verified'""",
                (student_id, school_id),
                fetch_one=True
            )
            if pending_docs['count'] == 0:
                query(
                    """UPDATE students SET verification_status = 'Verified'
                       WHERE id = %s AND school_id = %s""",
                    (student_id, school_id)
                )
                _log_school_activity(
                    session['user_id'],
                    'VERIFY_STUDENT',
                    f'Verified student {student_id}',
                    school_id
                )
                flash('Student fully verified.', 'success')
            else:
                flash('Not all documents are verified yet.', 'warning')
        
        return redirect(url_for('gr.verify', student_id=student_id))
    
    documents = query(
        """SELECT dv.* FROM document_verification dv
           JOIN students s ON s.id = dv.student_id
           WHERE s.id = %s AND s.school_id = %s
           ORDER BY dv.id DESC""",
        (student_id, school_id),
        fetch=True
    )
    for document in documents or []:
        document['file_available'] = bool(_document_upload_path(document.get('document_path')))
    
    doc_types = ['Birth Certificate', 'Previous School Record', 'ID Proof', 'Address Proof', 'Other']
    
    return render_template('gr_office/register.html', student=student, documents=documents, 
                         doc_types=doc_types, mode='verify')


def _document_upload_path(file_path):
    if not file_path:
        return None

    if file_path.startswith('private/student_documents/'):
        filename = file_path.removeprefix('private/student_documents/')
        if not filename or Path(filename).name != filename or '/' in filename or '\\' in filename:
            return None
        root = Path(current_app.config.get(
            'PRIVATE_DOCUMENTS_FOLDER',
            os.path.join(current_app.instance_path, 'student_documents')
        )).resolve()
        candidate = (root / filename).resolve()
    elif file_path.startswith('uploads/documents/'):
        relative_name = file_path.removeprefix('uploads/documents/')
        if not relative_name or Path(relative_name).name != relative_name or '/' in relative_name or '\\' in relative_name:
            return None
        root = (Path(current_app.static_folder) / 'uploads' / 'documents').resolve()
        candidate = (root / relative_name).resolve()
    else:
        return None

    try:
        candidate.relative_to(root)
    except ValueError:
        return None
    return candidate if candidate.is_file() else None


@gr_bp.route('/document/<int:doc_id>')
@login_required(['IT_Admin'])
def document_file(doc_id):
    school_id = session['school_id']
    document = query(
        """SELECT dv.document_path, dv.document_type, s.id AS student_id
           FROM document_verification dv
           JOIN students s ON s.id = dv.student_id
           WHERE dv.id = %s AND s.school_id = %s""",
        (doc_id, school_id),
        fetch_one=True
    )
    file_path = _document_upload_path(document['document_path']) if document else None
    if not file_path:
        abort(404, description='This document file is no longer available. Upload a replacement document.')

    return send_file(
        file_path,
        as_attachment=request.args.get('download') == '1',
        download_name=f"student-{document['student_id']}-{document['document_type']}{file_path.suffix}"
    )


@gr_bp.route('/upload-docs')
@login_required(['IT_Admin'])
def upload_docs():
    school_id = session['school_id']
    students = query(
        """SELECT s.id, s.name, s.student_system_id, s.verification_status,
                  sec.name as section_name, g.name as grade_name
           FROM students s
           LEFT JOIN sections sec ON s.section_id = sec.id
           LEFT JOIN grades g ON sec.grade_id = g.id
           WHERE s.school_id = %s AND s.status IN ('Active', 'PendingLogin')
           ORDER BY g.name, sec.name, s.roll_number""",
        (school_id,),
        fetch=True
    )
    return render_template('gr_office/upload_docs.html', students=students)
