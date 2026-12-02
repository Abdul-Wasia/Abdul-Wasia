"""Read-only SchoolSync database readiness check for Azure SSH or local staging.

Run: python azure_preflight.py
Exit code 0 means basic database tables respond; it does not validate browser sessions,
dashboard behavior, data correctness, or tenant-isolation guarantees.
Never print credentials or personal records.
"""
import sys


def main():
    try:
        from config import Config
        from database.connection import get_db
    except Exception as exc:
        print(f"FAIL configuration/import: {type(exc).__name__}")
        return 1

    print(f"Backend selected: {Config.DB_BACKEND}")
    if Config.DB_BACKEND == "postgresql":
        print(f"PostgreSQL URI configured: {bool(Config.DATABASE_URL)}")
    else:
        print(f"MySQL host configured: {bool(Config.DB_HOST)}")

    conn = get_db()
    if conn is None:
        print("FAIL database connection: check Azure app settings and database access.")
        return 1

    checks = (
        ("connection", "SELECT 1 AS total"),
        ("schools", "SELECT COUNT(*) AS total FROM schools"),
        ("users", "SELECT COUNT(*) AS total FROM users"),
        ("user_roles", "SELECT COUNT(*) AS total FROM user_roles"),
    )
    try:
        cursor = conn.cursor(dictionary=True)
        try:
            for label, sql in checks:
                try:
                    cursor.execute(sql)
                    row = cursor.fetchone()
                    print(f"PASS {label}: {row['total']}")
                except Exception as exc:
                    print(f"FAIL {label}: {type(exc).__name__}")
                    return 1
        finally:
            cursor.close()
    finally:
        conn.close()
    print("PASS basic database readiness. Check Azure Log stream for dashboard errors.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
