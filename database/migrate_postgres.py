"""Apply pending PostgreSQL migrations atomically to the selected database."""
from pathlib import Path
import hashlib
import psycopg
from config import Config


def migrate(conn):
    with conn.transaction():
        conn.execute('SELECT pg_advisory_xact_lock(1935897196)')
        conn.execute('CREATE TABLE IF NOT EXISTS schoolsync_migrations (name text PRIMARY KEY, digest text NOT NULL)')
        applied = dict(conn.execute('SELECT name, digest FROM schoolsync_migrations'))
        for path in sorted(Path(__file__).with_name('postgresql').glob('[0-9]*.sql')):
            sql = path.read_text(encoding='utf8')
            digest = hashlib.sha256(sql.encode()).hexdigest()
            if path.name in applied:
                if applied[path.name] != digest:
                    raise RuntimeError(f'Applied migration changed: {path.name}')
                continue
            conn.execute(sql)
            conn.execute('INSERT INTO schoolsync_migrations VALUES (%s,%s)', (path.name, digest))


if __name__ == '__main__':
    if Config.DB_BACKEND != 'postgresql':
        raise SystemExit('Select DB_BACKEND=postgresql before migrating.')
    with psycopg.connect(Config.DATABASE_URL) as db:
        migrate(db)
