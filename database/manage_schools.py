"""SchoolSync Multi-School Provisioning and Management CLI

Usage:
    python -m database.manage_schools create --name "School Name" --code "CODE" --admin-username "admin" --admin-password "secret" ...
    python -m database.manage_schools list
    python -m database.manage_schools toggle <CODE> --status <Active|Inactive>
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[1]
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from database.connection import get_db, hash_password, query


def create_school(name: str, code: str, admin_username: str, admin_password: str,
                  admin_name: str | None = None, admin_email: str | None = None,
                  admin_phone: str | None = None, contact_email: str | None = None,
                  contact_phone: str | None = None, address: str | None = None) -> int | None:
    code = code.strip().upper()
    name = name.strip()
    admin_username = admin_username.strip()

    if not code or not name or not admin_username or not admin_password:
        print("Error: Name, Code, Admin Username, and Admin Password are required.")
        return None

    # Check if school code already exists
    existing = query("SELECT id FROM schools WHERE code = %s", (code,), fetch_one=True)
    if existing:
        print(f"Error: A school with code '{code}' already exists (ID: {existing['id']}).")
        return None

    conn = get_db()
    if not conn:
        print("Error: Could not connect to database.")
        return None

    cursor = conn.cursor(dictionary=True)
    try:
        # 1. Insert School
        cursor.execute(
            """
            INSERT INTO schools (name, code, status, contact_email, contact_phone, address)
            VALUES (%s, %s, 'Active', %s, %s, %s)
            """,
            (name, code, contact_email or admin_email, contact_phone or admin_phone, address)
        )
        school_id = cursor.lastrowid

        # 2. Insert IT Admin User for this School
        hashed_pw = hash_password(admin_password)
        cursor.execute(
            """
            INSERT INTO users (school_id, username, password, user_type, email, phone, is_active)
            VALUES (%s, %s, %s, 'IT_Admin', %s, %s, 1)
            """,
            (school_id, admin_username, hashed_pw, admin_email, admin_phone)
        )
        user_id = cursor.lastrowid

        # 3. Insert it_admins profile
        cursor.execute(
            """
            INSERT INTO it_admins (user_id, name, phone, role)
            VALUES (%s, %s, %s, 'School Administrator')
            """,
            (user_id, admin_name or f"{name} Admin", admin_phone)
        )

        conn.commit()
        print(f"Successfully provisioned school '{name}' (Code: {code}, School ID: {school_id})")
        print(f"Initial IT Admin created: username='{admin_username}' (User ID: {user_id})")
        return school_id

    except Exception as e:
        conn.rollback()
        print(f"Error during school provisioning: {e}")
        return None
    finally:
        cursor.close()
        conn.close()


def list_schools() -> None:
    schools = query(
        """
        SELECT s.id, s.name, s.code, s.status, s.created_at,
               (SELECT COUNT(*) FROM users u WHERE u.school_id = s.id) as user_count,
               (SELECT COUNT(*) FROM students st WHERE st.school_id = s.id) as student_count,
               (SELECT COUNT(*) FROM teachers t WHERE t.school_id = s.id) as teacher_count
        FROM schools s
        ORDER BY s.id ASC
        """,
        fetch=True
    )
    if not schools:
        print("No schools registered in the database.")
        return

    print("=" * 90)
    print(f"{'ID':<4} | {'Code':<10} | {'Name':<30} | {'Status':<9} | {'Users':<6} | {'Students':<8} | {'Teachers':<8}")
    print("-" * 90)
    for s in schools:
        print(f"{s['id']:<4} | {s['code']:<10} | {s['name'][:30]:<30} | {s['status']:<9} | {s['user_count']:<6} | {s['student_count']:<8} | {s['teacher_count']:<8}")
    print("=" * 90)


def toggle_school_status(code: str, status: str) -> bool:
    code = code.strip().upper()
    status = status.capitalize()
    if status not in ('Active', 'Inactive'):
        print("Error: Status must be 'Active' or 'Inactive'.")
        return False

    school = query("SELECT id, name FROM schools WHERE code = %s", (code,), fetch_one=True)
    if not school:
        print(f"Error: School with code '{code}' not found.")
        return False

    res = query("UPDATE schools SET status = %s WHERE id = %s", (status, school['id']))
    print(f"School '{school['name']}' ({code}) status updated to {status}.")
    return True


def main():
    parser = argparse.ArgumentParser(description="SchoolSync Multi-School Management CLI")
    subparsers = parser.add_subparsers(dest="command")

    # create
    create_p = subparsers.add_parser("create", help="Create a new school and IT Admin")
    create_p.add_argument("--name", required=True, help="Full name of the school")
    create_p.add_argument("--code", required=True, help="Unique uppercase school code (e.g. BHS01)")
    create_p.add_argument("--admin-username", required=True, help="Username for the school's IT Admin")
    create_p.add_argument("--admin-password", required=True, help="Password for the school's IT Admin")
    create_p.add_argument("--admin-name", default=None, help="Full name of IT Admin")
    create_p.add_argument("--admin-email", default=None, help="Email address of IT Admin")
    create_p.add_argument("--admin-phone", default=None, help="Phone number of IT Admin")
    create_p.add_argument("--contact-email", default=None, help="General contact email for the school")
    create_p.add_argument("--contact-phone", default=None, help="General contact phone for the school")
    create_p.add_argument("--address", default=None, help="Campus physical address")

    # list
    subparsers.add_parser("list", help="List all registered schools")

    # toggle
    toggle_p = subparsers.add_parser("toggle", help="Update school active/inactive status")
    toggle_p.add_argument("code", help="School code")
    toggle_p.add_argument("--status", required=True, choices=["Active", "Inactive", "active", "inactive"])

    args = parser.parse_args()

    if args.command == "create":
        create_school(
            name=args.name,
            code=args.code,
            admin_username=args.admin_username,
            admin_password=args.admin_password,
            admin_name=args.admin_name,
            admin_email=args.admin_email,
            admin_phone=args.admin_phone,
            contact_email=args.contact_email,
            contact_phone=args.contact_phone,
            address=args.address,
        )
    elif args.command == "list":
        list_schools()
    elif args.command == "toggle":
        toggle_school_status(args.code, args.status)
    else:
        parser.print_help()


if __name__ == "__main__":
    main()
