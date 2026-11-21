"""SchoolSync Multi-School Provisioning and Management CLI

Usage:
    python -m database.manage_schools create --name "School Name" --code "CODE" --admin-username "admin" --admin-password "secret" ...
    python -m database.manage_schools list
    python -m database.manage_schools toggle <CODE> --status <Active|Inactive>
"""

from __future__ import annotations

import argparse
from datetime import date, timedelta
from getpass import getpass
import sys
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[1]
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from database.connection import get_db, hash_password, query


def create_school(name: str, code: str, admin_username: str, admin_password: str,
                  admin_name: str | None = None, admin_email: str | None = None,
                  admin_phone: str | None = None, contact_email: str | None = None,
                  contact_phone: str | None = None, address: str | None = None,
                  subscription_expires_on: date | None = None) -> int | None:
    code = code.strip().upper()
    name = name.strip()
    admin_username = admin_username.strip()

    if not code or not name or not admin_username or not admin_password:
        print("Error: Name, Code, Admin Username, and Admin Password are required.")
        return None
    if subscription_expires_on is None:
        subscription_expires_on = date.today() + timedelta(days=30)
    if subscription_expires_on < date.today():
        print("Error: School access expiry cannot be in the past.")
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
            INSERT INTO schools
                (name, code, status, subscription_expires_on, contact_email, contact_phone, address)
            VALUES (%s, %s, 'Active', %s, %s, %s, %s)
            """,
            (name, code, subscription_expires_on, contact_email or admin_email,
             contact_phone or admin_phone, address)
        )
        school_id = cursor.lastrowid

        # 2. Initialize the school's admission intake independently.
        cursor.execute(
            """
            INSERT INTO admission_intake (school_id, is_open)
            VALUES (%s, 0)
            """,
            (school_id,)
        )

        # 3. Insert IT Admin User for this School
        hashed_pw = hash_password(admin_password)
        cursor.execute(
            """
            INSERT INTO users (school_id, username, password, user_type, email, phone, is_active)
            VALUES (%s, %s, %s, 'IT_Admin', %s, %s, 1)
            """,
            (school_id, admin_username, hashed_pw, admin_email, admin_phone)
        )
        user_id = cursor.lastrowid

        # 4. Insert it_admins profile
        cursor.execute(
            """
            INSERT INTO it_admins (user_id, name, phone, role)
            VALUES (%s, %s, %s, 'School Administrator')
            """,
            (user_id, admin_name or f"{name} Admin", admin_phone)
        )

        conn.commit()
        print(
            f"Successfully provisioned school '{name}' (Code: {code}, School ID: {school_id}, "
            f"access through {subscription_expires_on.isoformat()})"
        )
        print(f"Initial IT Admin created: username='{admin_username}' (User ID: {user_id})")
        return school_id

    except Exception as e:
        conn.rollback()
        print(f"Error during school provisioning: {e}")
        return None
    finally:
        cursor.close()
        conn.close()


def create_super_admin(username: str, password: str, name: str | None = None,
                       email: str | None = None, phone: str | None = None) -> int | None:
    """Create or update a platform-level Super Administrator.

    A Super Administrator can see every school, provision new schools and
    switch into a school's workspace. The account still belongs to a school
    row (the first school) so the existing session model stays intact.
    """
    username = username.strip()
    if not username or not password:
        print("Error: Super admin username and password are required.")
        return None

    school = query(
        "SELECT id, name, code FROM schools ORDER BY id ASC LIMIT 1",
        fetch_one=True
    )
    if not school:
        print("Error: No school exists yet. Create a school before adding a platform administrator.")
        return None

    display_name = name or username
    hashed_pw = hash_password(password)

    existing = query(
        """SELECT id, school_id, is_super_admin
           FROM users
           WHERE username = %s
           ORDER BY is_super_admin DESC, id ASC
           LIMIT 1""",
        (username,),
        fetch_one=True
    )

    if existing:
        user_id = existing['id']
        query(
            """UPDATE users
               SET password = %s, user_type = 'IT_Admin', is_active = 1,
                   is_super_admin = 1, email = COALESCE(%s, email),
                   phone = COALESCE(%s, phone)
               WHERE id = %s""",
            (hashed_pw, email, phone, user_id)
        )
        profile = query("SELECT id FROM it_admins WHERE user_id = %s", (user_id,), fetch_one=True)
        if profile:
            query(
                """UPDATE it_admins
                   SET name = %s, phone = COALESCE(%s, phone), role = 'Platform Administrator'
                   WHERE user_id = %s""",
                (display_name, phone, user_id)
            )
        else:
            query(
                """INSERT INTO it_admins (user_id, name, phone, role)
                   VALUES (%s, %s, %s, 'Platform Administrator')""",
                (user_id, display_name, phone)
            )
        print(f"Platform administrator '{username}' updated (User ID: {user_id}).")
        return user_id

    user_id = query(
        """INSERT INTO users
               (school_id, username, password, user_type, email, phone, is_active, is_super_admin)
           VALUES (%s, %s, %s, 'IT_Admin', %s, %s, 1, 1)""",
        (school['id'], username, hashed_pw, email, phone)
    )
    if not user_id:
        print("Error: Could not create the platform administrator account.")
        return None

    query(
        """INSERT INTO it_admins (user_id, name, phone, role)
           VALUES (%s, %s, %s, 'Platform Administrator')""",
        (user_id, display_name, phone)
    )
    print(f"Platform administrator '{username}' created (User ID: {user_id}).")
    print(f"Login with any school code (for example '{school['code']}') plus this username and password.")
    return user_id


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
    create_p.add_argument(
        "--admin-password",
        default=None,
        help="Password for the school's IT Admin (prompted securely when omitted)"
    )
    create_p.add_argument("--admin-name", default=None, help="Full name of IT Admin")
    create_p.add_argument("--admin-email", default=None, help="Email address of IT Admin")
    create_p.add_argument("--admin-phone", default=None, help="Phone number of IT Admin")
    create_p.add_argument("--contact-email", default=None, help="General contact email for the school")
    create_p.add_argument("--contact-phone", default=None, help="General contact phone for the school")
    create_p.add_argument("--address", default=None, help="Campus physical address")
    create_p.add_argument(
        "--expires-on",
        default=None,
        help="School access expiry date (YYYY-MM-DD; defaults to 30 days from today)"
    )

    # create-super-admin
    super_p = subparsers.add_parser(
        "create-super-admin",
        help="Create or update a platform Super Administrator"
    )
    super_p.add_argument("--username", required=True, help="Platform admin username")
    super_p.add_argument(
        "--password",
        default=None,
        help="Platform admin password (prompted securely when omitted)"
    )
    super_p.add_argument("--name", default=None, help="Full name of the platform admin")
    super_p.add_argument("--email", default=None, help="Email address of the platform admin")
    super_p.add_argument("--phone", default=None, help="Phone number of the platform admin")

    # list
    subparsers.add_parser("list", help="List all registered schools")

    # toggle
    toggle_p = subparsers.add_parser("toggle", help="Update school active/inactive status")
    toggle_p.add_argument("code", help="School code")
    toggle_p.add_argument("--status", required=True, choices=["Active", "Inactive", "active", "inactive"])

    args = parser.parse_args()

    if args.command == "create":
        try:
            expires_on = date.fromisoformat(args.expires_on) if args.expires_on else None
        except ValueError:
            parser.error("--expires-on must use YYYY-MM-DD format.")
        admin_password = args.admin_password
        if admin_password is None:
            admin_password = getpass("Initial IT Admin password: ")
            confirmation = getpass("Confirm password: ")
            if not admin_password or admin_password != confirmation:
                parser.error("Admin passwords must be non-empty and match.")
        create_school(
            name=args.name,
            code=args.code,
            admin_username=args.admin_username,
            admin_password=admin_password,
            admin_name=args.admin_name,
            admin_email=args.admin_email,
            admin_phone=args.admin_phone,
            contact_email=args.contact_email,
            contact_phone=args.contact_phone,
            address=args.address,
            subscription_expires_on=expires_on,
        )
    elif args.command == "create-super-admin":
        password = args.password
        if password is None:
            password = getpass("Platform admin password: ")
            confirmation = getpass("Confirm password: ")
            if not password or password != confirmation:
                parser.error("Admin passwords must be non-empty and match.")
        create_super_admin(
            username=args.username,
            password=password,
            name=args.name,
            email=args.email,
            phone=args.phone,
        )
    elif args.command == "list":
        list_schools()
    elif args.command == "toggle":
        toggle_school_status(args.code, args.status)
    else:
        parser.print_help()


if __name__ == "__main__":
    main()
