from database.connection import query


ROLE_ORDER = ('IT_Admin', 'Principal', 'Finance', 'FA', 'Teacher', 'Student')
ROLE_LABELS = {
    'IT_Admin': 'School Admin',
    'Principal': 'Principal',
    'Finance': 'Finance',
    'FA': 'Faculty Advisor',
    'Teacher': 'Teacher',
    'Student': 'Student',
}
ROLE_CHOICES = [{'value': role, 'label': ROLE_LABELS[role]} for role in ROLE_ORDER]
ROLE_DASHBOARDS = {
    'IT_Admin': 'admin.dashboard',
    'Principal': 'principal.dashboard',
    'Finance': 'finance.dashboard',
    'FA': 'fa.dashboard',
    'Teacher': 'teacher.dashboard',
    'Student': 'student.dashboard',
}


def get_user_roles(user_id, school_id, default_role=None, query_fn=None):
    execute_query = query_fn or query
    role_rows = execute_query(
        """SELECT user_type FROM user_roles
           WHERE user_id = %s AND school_id = %s
           ORDER BY FIELD(user_type, 'IT_Admin', 'Principal', 'Finance', 'FA', 'Teacher', 'Student')""",
        (user_id, school_id),
        fetch=True
    ) or []
    roles = [row['user_type'] for row in role_rows if row.get('user_type') in ROLE_ORDER]
    if roles:
        return roles

    if default_role not in ROLE_ORDER:
        return []

    execute_query(
        """INSERT IGNORE INTO user_roles (user_id, school_id, user_type)
           SELECT id, school_id, user_type FROM users
           WHERE id = %s AND school_id = %s AND user_type = %s""",
        (user_id, school_id, default_role)
    )
    role_rows = execute_query(
        """SELECT user_type FROM user_roles
           WHERE user_id = %s AND school_id = %s
           ORDER BY FIELD(user_type, 'IT_Admin', 'Principal', 'Finance', 'FA', 'Teacher', 'Student')""",
        (user_id, school_id),
        fetch=True
    ) or []
    return [row['user_type'] for row in role_rows if row.get('user_type') in ROLE_ORDER]
