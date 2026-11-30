"""Initialize an empty demo database or add one new synthetic trial tenant."""
import argparse
from datetime import date, timedelta
from getpass import getpass
from pathlib import Path
import re

from database.connection import get_db, hash_password
from config import Config


ROSTER = {
    'IT_Admin': ('admin', 'Samira Ali', 'it_admins'),
    'Principal': ('principal', 'Daniel Malik', 'principals'),
    'FA': ('advisor', 'Nadia Khan', 'fa'),
    'Finance': ('finance', 'Mina Shah', 'finance_office'),
    'Teacher': ('teacher', 'Elias Noor', 'teachers'),
    'Student': ('student', 'Sana Ahmed', 'students'),
}


def initialize(cursor):
    if Config.DB_BACKEND == 'postgresql':
        from database.migrate_postgres import migrate
        raw = cursor.raw.connection
        if raw.execute("SELECT 1 FROM information_schema.tables WHERE table_schema=current_schema() LIMIT 1").fetchone():
            raise ValueError('Initialization requires an empty database.')
        migrate(raw)
        cursor.execute("INSERT INTO schools (name,code,status) VALUES ('System','SYSTEM','Inactive')")
        return
    cursor.execute('SHOW TABLES')
    if cursor.fetchall():
        raise ValueError('Initialization requires an empty database.')
    # The development schema also contains DROP DATABASE and public logins.
    # Only extract table definitions; never run the dump or its seed inserts.
    schema = Path(__file__).with_name('schema.sql').read_text(encoding='utf8')
    for ddl in re.findall(r'^CREATE TABLE\b[^;]+;', schema, re.M):
        cursor.execute(ddl)
    # The admission migration requires school 1. No login belongs to it.
    cursor.execute("INSERT INTO schools (id,name,code,status) VALUES (1,'System','SYSTEM','Inactive')")


def add_school(cursor, code, name, days, passwords):
    if not 15 <= days <= 20 or not re.fullmatch(r'[A-Z0-9_-]{1,32}', code) or code in {'DEMO', 'SYSTEM'}:
        raise ValueError('Choose a new school code and a 15–20 day trial.')
    if any(len(passwords[r]) < 12 for r in ROSTER) or len(set(passwords.values())) != len(ROSTER):
        raise ValueError('Choose a different password of at least 12 characters per role.')
    def insert(sql, *params):
        cursor.execute(sql, params)
        return cursor.lastrowid

    # Unique school code prevents reseeding or extending an existing trial.
    school = insert('INSERT INTO schools (code,name,subscription_expires_on) VALUES (%s,%s,%s)',
                    code, name, date.today() + timedelta(days=days-1))
    insert('INSERT INTO admission_intake (school_id,is_open) VALUES (%s,0)', school)
    grade = insert('INSERT INTO grades (school_id,name) VALUES (%s,%s)', school, 'Grade 8')
    section = insert('INSERT INTO sections (grade_id,name) VALUES (%s,%s)', grade, 'A')
    subject = insert('INSERT INTO subjects (grade_id,subject_name) VALUES (%s,%s)', grade, 'Mathematics')
    for role, (login, full_name, table) in ROSTER.items():
        user = insert('INSERT INTO users (school_id,username,password,user_type) VALUES (%s,%s,%s,%s)',
                      school, login, hash_password(passwords[role]), role)
        insert('INSERT INTO user_roles (user_id,school_id,user_type) VALUES (%s,%s,%s)', user, school, role)
        if role == 'Student':
            student = insert("""INSERT INTO students (school_id,user_id,name,student_system_id,section_id,roll_number,status)
                            VALUES (%s,%s,%s,%s,%s,'01','Active')""", school,user,full_name,f'SS-{user}',section)
        elif role == 'Teacher':
            teacher = insert('INSERT INTO teachers (school_id,user_id,name,subject) VALUES (%s,%s,%s,%s)',
                             school,user,full_name,'Mathematics')
        elif role == 'Finance':
            insert('INSERT INTO finance_office (school_id,user_id,name) VALUES (%s,%s,%s)',school,user,full_name)
        else:
            insert(f'INSERT INTO {table} (user_id,name) VALUES (%s,%s)',user,full_name)
    assignment = insert('INSERT INTO subject_teachers (teacher_id,section_id,subject_id) VALUES (%s,%s,%s)',teacher,section,subject)
    insert('INSERT INTO timetable_course_loads (assignment_id,periods_per_week) VALUES (%s,2)', assignment)
    insert("INSERT INTO school_timetable_periods VALUES (%s,1,'Period 1','08:30','09:15')",school)
    for day in ('Monday','Wednesday'):
        insert('INSERT INTO school_timetable_days (school_id,day) VALUES (%s,%s)',school,day)
        insert('INSERT INTO teacher_availability (school_id,teacher_id,day,period) VALUES (%s,%s,%s,1)', school,teacher,day)
    insert("INSERT INTO teacher_availability_submissions (school_id,teacher_id,status) VALUES (%s,%s,'Reviewed')",school,teacher)
    insert("INSERT INTO attendance (student_id,section_id,subject_id,teacher_id,date,status) VALUES (%s,%s,%s,%s,CURDATE(),'Present')",student,section,subject,teacher)
    return school


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    cmds = parser.add_subparsers(dest='command', required=True)
    cmds.add_parser('init-empty')
    school = cmds.add_parser('add-school')
    school.add_argument('--code', required=True)
    school.add_argument('--name', required=True)
    school.add_argument('--days', type=int, choices=range(15,21), default=18)
    args = parser.parse_args()
    passwords = ({role: getpass(f'{args.code} / {row[0]} password: ') for role,row in ROSTER.items()}
                 if args.command == 'add-school' else {})
    conn = get_db()
    if conn is None:
        parser.exit(1,'Database unavailable.\n')
    try:
        with conn.cursor() as cursor:
            if args.command == 'init-empty':
                initialize(cursor)
            else:
                add_school(cursor,args.code.upper(),args.name,args.days,passwords)
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


if __name__ == '__main__':
    main()
