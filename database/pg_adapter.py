"""PostgreSQL implementation of SchoolSync's small DB-API cursor contract.

Only application-owned SQL templates enter this module. User values remain
driver-bound parameters, including for rewritten tenant-scoped mutations.
"""
import re
from functools import lru_cache
from psycopg import ClientCursor
from psycopg.rows import dict_row, tuple_row


CONFLICT_KEYS = {
    'school_leave_policies': 'school_id', 'school_academic_settings': 'school_id',
    'parent_whatsapp_consents': 'school_id,student_id,parent_phone',
    'student_board_profiles': 'school_id,student_id,board_name,academic_session,grade_level,part',
    'student_academic_roll_records': 'school_id,student_id,grade_level,academic_session,record_type',
    'board_result_publications': 'batch_id', 'board_document_items': 'batch_id,student_id,document_type',
    'student_certificates': 'certificate_number', 'teacher_attendance': 'teacher_id,date',
    'timetable_course_loads': 'assignment_id', 'subject_teachers': 'teacher_id,subject_id,section_id',
    'student_fees': 'student_id,month_year', 'fee_structure': 'grade_id', 'teacher_payroll_profiles': 'teacher_id',
    'attendance': 'student_id,section_id,subject_id,date', 'submissions': 'assignment_id,student_id',
    'homework_submissions': 'homework_id,student_id', 'teacher_availability_submissions': 'teacher_id',
}
NO_ID = {'school_academic_settings','school_leave_policies','school_timetable_day_period_counts',
         'school_timetable_days','school_timetable_periods','teacher_availability','teacher_availability_submissions',
         'timetable_course_loads','user_roles'}


@lru_cache(maxsize=1024)
def statement(template):
    sql = template.strip().rstrip(';')
    # Joined writes: retain the entire original scoped join as an ID subquery.
    delete = re.fullmatch(r'DELETE (\w+) FROM (\w+) \1\s+(JOIN .+)', sql, re.I|re.S)
    update = re.fullmatch(r'UPDATE (\w+) (\w+)\s+(JOIN .+?)\s+SET (.+?)\s+WHERE (.+)', sql, re.I|re.S)
    if delete:
        alias, table, joins = delete.groups()
        sql = f'DELETE FROM {table} WHERE id IN (SELECT {alias}.id FROM {table} {alias} {joins})'
    elif update:
        table, alias, joins, assignments, filters = update.groups()
        sql = f'UPDATE {table} SET {assignments.replace(alias+".", "")} WHERE id IN (SELECT {alias}.id FROM {table} {alias} {joins} WHERE {filters})'

    sql = re.sub(r'DATE_SUB\(CURDATE\(\),\s*INTERVAL (\d+) DAY\)', r'(CURRENT_DATE - \1)', sql)
    sql = sql.replace('CURDATE()', 'CURRENT_DATE').replace('DAY(date)', 'EXTRACT(DAY FROM date)')
    sql = re.sub(r'FIELD\(([\w.]+),\s*([^()]+?)\)', r'COALESCE(array_position(ARRAY[\2], \1::text),0)', sql)
    sql = sql.replace(' LIKE %s', ' ILIKE %s')
    sql = re.sub(r' / COUNT\(([^)]+)\)', r' * 1.0 / NULLIF(COUNT(\1),0)', sql)
    sql = sql.replace("SUM(a.status = 'Present')", "SUM(CASE WHEN a.status = 'Present' THEN 1.0 ELSE 0 END)")
    insert = re.match(r'INSERT (IGNORE )?INTO (\w+)\b', sql, re.I)
    returns_id = False
    if insert:
        ignore, table = insert.groups()
        if ignore:
            sql = sql.replace('INSERT IGNORE', 'INSERT', 1) + ' ON CONFLICT DO NOTHING'
        if 'ON DUPLICATE KEY UPDATE' in sql:
            body, changes = sql.split('ON DUPLICATE KEY UPDATE')
            changes = changes.replace('id = LAST_INSERT_ID(id),', '')
            changes = re.sub(r'VALUES\((\w+)\)', r'EXCLUDED.\1', changes)
            sql = f'{body} ON CONFLICT ({CONFLICT_KEYS[table]}) DO UPDATE SET {changes}'
        returns_id = table not in NO_ID
        if returns_id:
            sql += ' RETURNING id'
    return sql, returns_id


class Cursor:
    def __init__(self, conn, dictionary):
        self.raw = ClientCursor(conn, row_factory=dict_row if dictionary else tuple_row)
        self.lastrowid = None

    def execute(self, sql, params=None):
        sql, returns_id = statement(sql)
        self.raw.execute(sql, tuple(int(p) if isinstance(p, bool) else p for p in params) if params else None)
        self.lastrowid = None
        if returns_id:
            row = self.raw.fetchone()
            if row:
                self.lastrowid = row['id'] if isinstance(row, dict) else row[0]

    def executemany(self, sql, rows):
        for params in rows:
            self.execute(sql, params)

    def __getattr__(self, name):
        return getattr(self.raw, name)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.raw.close()


class Connection:
    def __init__(self, raw):
        self.raw = raw

    def cursor(self, dictionary=False, buffered=False):
        return Cursor(self.raw, dictionary)

    def __getattr__(self, name):
        return getattr(self.raw, name)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.raw.close()
