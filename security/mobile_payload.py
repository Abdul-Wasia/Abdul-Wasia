"""Decode native JSON/multipart form values without losing repeated fields."""
import json

from flask import abort, request
from werkzeug.datastructures import ImmutableMultiDict


def mobile_form():
    if request.is_json:
        payload = request.get_json(silent=True)
    elif 'payload' in request.form:
        if set(request.form) - {'payload', 'csrf_token'}:
            abort(400)
        try:
            payload = json.loads(request.form['payload'])
        except (ValueError, TypeError):
            abort(400)
    else:
        return request.form
    if not isinstance(payload, dict) or len(payload) > 2048:
        abort(400)
    pairs = []
    for key, value in payload.items():
        if not isinstance(key, str) or len(key) > 100:
            abort(400)
        values = value if isinstance(value, list) else [value]
        if len(values) > 2048:
            abort(400)
        for item in values:
            if not isinstance(item, (str, int, float, bool)) or len(str(item)) > 16000:
                abort(400)
            pairs.append((key, str(item)))
    return ImmutableMultiDict(pairs)
