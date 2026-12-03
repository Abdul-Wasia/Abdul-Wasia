"""Shared presentation boundary: browser templates or explicit mobile JSON.

Only server-owned API boundaries set ``g.mobile_api``. Business handlers,
their decorators, transactions, validation and protected files remain shared.
"""
from datetime import date, datetime, time, timedelta
from decimal import Decimal

from flask import g, jsonify, render_template as flask_render_template


def public_data(value):
    if isinstance(value, dict):
        return {
            str(key): public_data(item) for key, item in value.items()
            if not any(part in str(key).lower() for part in (
                'password', 'secret', 'token', 'api_key', 'file_path',
                'document_path', 'attachment_path',
            )) and not callable(item)
        }
    if isinstance(value, (list, tuple, set)):
        return [public_data(item) for item in value]
    if isinstance(value, (datetime, date, time)):
        return value.isoformat()
    if isinstance(value, (Decimal, timedelta)):
        return str(value)
    if value is None or isinstance(value, (str, int, float, bool)):
        return value
    # Template helpers and Python objects never become an API surface.
    return None


def render_template(template, **context):
    if getattr(g, 'mobile_api', False):
        data = public_data(context)
        # Only the original applicant-creation response may disclose the new
        # private code once. Staff/status/list responses never expose it.
        if template == 'admission/confirmation.html' and getattr(g, 'mobile_admission_creation', False):
            data['access_code'] = context.get('access_token')
            data['expires_at'] = public_data(context.get('token_expires_at'))
        return jsonify({'success': True, 'data': data})
    return flask_render_template(template, **context)
