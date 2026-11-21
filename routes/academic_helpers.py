import re


CLASS_11_12_STREAMS = (
    'Pre-Engineering',
    'Pre-Medical',
    'Computer Science (ICS)',
    'Commerce (I.Com)',
    'Humanities (FA)',
)

SSC_STREAMS = (
    'Science (Biology)',
    'Science (Computer Science)',
    'General / Humanities',
)

KG_TO_8_STREAM = 'No Group / General'
INTERNAL_EXAM_TYPES = (
    'Quiz',
    'Assignment',
    'Monthly Test',
    'First Term',
    'Mid-Term',
    'Final-Term',
    'Final Term',
    'Pre-Board / Send-Up',
)


def grade_level_from_name(grade_name):
    if not grade_name:
        return None

    match = re.search(
        r'(?<!\d)(9|10|11|12)(?:th)?(?!\d)',
        grade_name,
        re.IGNORECASE,
    )
    if match:
        return int(match.group(1))

    roman_levels = (
        (12, r'(?<![A-Z])XII(?![A-Z])'),
        (11, r'(?<![A-Z])XI(?![A-Z])'),
        (10, r'(?<![A-Z])X(?![A-Z])'),
        (9, r'(?<![A-Z])IX(?![A-Z])'),
    )
    for level, pattern in roman_levels:
        if re.search(pattern, grade_name, re.IGNORECASE):
            return level
    return None


def stream_for_grade_level(grade_name):
    level = grade_level_from_name(grade_name)
    if level is not None and level <= 8:
        return KG_TO_8_STREAM
    return None


LEGACY_SINDH_GRADES = (
    ('A-1', 80, 100, True, 1),
    ('A', 70, 79.99, True, 2),
    ('B', 60, 69.99, True, 3),
    ('C', 50, 59.99, True, 4),
    ('D', 40, 49.99, True, 5),
    ('E', 33, 39.99, True, 6),
    ('Fail', 0, 32.99, False, 7),
)

NEW_SINDH_GRADES = (
    ('A++', 96, 100, True, 1),
    ('A+', 91, 95.99, True, 2),
    ('A', 86, 90.99, True, 3),
    ('B++', 81, 85.99, True, 4),
    ('B+', 76, 80.99, True, 5),
    ('B', 71, 75.99, True, 6),
    ('C+', 61, 70.99, True, 7),
    ('C', 51, 60.99, True, 8),
    ('D', 40, 50.99, True, 9),
    ('U', 0, 39.99, False, 10),
)


def grading_scheme_for(class_level, academic_session, result_scope='External'):
    if result_scope == 'External':
        try:
            year = int(str(academic_session).split('-')[0])
        except (TypeError, ValueError):
            year = 0
        level = int(class_level)
        uses_new_scale = (
            (level in {9, 11} and year >= 2026)
            or (level in {10, 12} and year >= 2027)
        )
        if uses_new_scale:
            return 'SINDH_10_POINT_2026', 40.0, NEW_SINDH_GRADES
        return 'LEGACY_SINDH_7_POINT', 33.0, LEGACY_SINDH_GRADES
    return 'CUSTOM_INTERNAL', 40.0, NEW_SINDH_GRADES


def evaluate_percentage(
    marks_obtained,
    total_marks,
    class_level,
    academic_session,
    result_scope='External',
):
    if total_marks is None or float(total_marks) <= 0:
        return None

    percentage = float(marks_obtained) / float(total_marks) * 100.0
    scheme, pass_mark, grade_rows = grading_scheme_for(
        class_level,
        academic_session,
        result_scope,
    )
    for label, minimum, maximum, is_pass, _ in grade_rows:
        if minimum <= percentage <= maximum:
            return {
                'percentage': round(percentage, 2),
                'grade': label,
                'passed': bool(is_pass and percentage >= pass_mark),
                'pass_mark': pass_mark,
                'scheme': scheme,
            }
    return {
        'percentage': round(percentage, 2),
        'grade': 'U',
        'passed': False,
        'pass_mark': pass_mark,
        'scheme': scheme,
    }
