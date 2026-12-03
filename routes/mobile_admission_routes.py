"""Applicant APIs reuse the original private-code admission workflow."""
from flask import Blueprint, current_app, g, jsonify, request, session
from werkzeug.exceptions import HTTPException

from routes import admission_routes
from routes.academic_helpers import SSC_STREAMS, CLASS_11_12_STREAMS, KG_TO_8_STREAM
from routes.mobile_routes import _invoke, fields
from security.csrf import get_csrf_token
from security.mobile_payload import mobile_form

mobile_admission_bp = Blueprint('mobile_admission', __name__, url_prefix='/api/mobile/public/admissions')


@mobile_admission_bp.before_request
def applicant_context():
    if request.method == 'POST':
        request.form = mobile_form()
    code = request.values.get('school_code') or session.get('admission_school_code')
    if not code or len(code) > 50:
        return jsonify({'error': 'An explicit school code is required.'}), 400
    g.mobile_api = True


@mobile_admission_bp.after_request
def applicant_headers(response):
    response.headers['Cache-Control'] = 'no-store, private'
    response.headers['Pragma'] = 'no-cache'
    response.headers['X-CSRFToken'] = get_csrf_token()
    return response


@mobile_admission_bp.errorhandler(HTTPException)
def applicant_error(error):
    return jsonify({'success': False, 'error': {
        403: 'Verify your private application access code before uploading corrections.',
        404: 'The selected school or application is unavailable.',
        413: 'The uploaded documents exceed the upload limit.',
        429: 'Too many attempts. Try again later.',
    }.get(error.code, 'The request could not be completed.')}), error.code


@mobile_admission_bp.route('', methods=['GET', 'POST'])
def application():
    g.mobile_admission_creation = request.method == 'POST'
    response = current_app.make_response(_invoke('admission.public_form', {}))
    if request.method == 'GET' and response.status_code == 200:
        payload = response.get_json()
        payload['fields'] = fields(
            'applicant_name', 'guardian_name', 'guardian_phone', 'contact_phone',
            'email?', 'address:multiline', 'previous_school', 'previous_grade',
            'applied_grade_id:number', 'dob:date', 'gender:select:Male|Female|Other')
        payload['fields'].append({'name': 'academic_stream', 'label': 'Academic stream', 'type': 'select',
                                  'required': False, 'options': list(dict.fromkeys([KG_TO_8_STREAM, *SSC_STREAMS, *CLASS_11_12_STREAMS]))})
        for category, field_name in admission_routes.UPLOAD_FIELDS.items():
            payload['fields'].append({'name': field_name, 'label': category, 'type': 'file', 'required': False})
        return jsonify(payload)
    return response


@mobile_admission_bp.route('/lookup', methods=['POST'])
def lookup():
    session.pop('_flashes', None)
    response = current_app.make_response(admission_routes.status_lookup())
    if response.status_code == 302 and session.get('admission_application_ref'):
        return _invoke('admission.status_view', {})
    failures = session.pop('_flashes', [])
    return jsonify({'success': False, 'error': '\n'.join(str(m) for _, m in failures)
                    or 'The application reference or private access code is invalid.'}), response.status_code if response.status_code >= 400 else 400


@mobile_admission_bp.route('/status')
def status():
    return _invoke('admission.status_view', {})


@mobile_admission_bp.route('/corrections', methods=['POST'])
def corrections():
    return _invoke('admission.submit_corrections', {})


@mobile_admission_bp.route('/close', methods=['POST'])
def close():
    for key in ('admission_application_ref', 'admission_application_school_id', 'admission_school_id', 'admission_school_code'):
        session.pop(key, None)
    return jsonify({'success': True})
