"""Explicit MySQL migration 020: read-only check/plan, separately approved apply.

Never imported/executed by a web worker. Credentials come from Config's existing
environment/secret store, never CLI arguments or logs. No seed or broad legacy
migration is executed. MySQL DDL can commit before a later failure: always retain
the reviewed backup and widened column on an application rollback.
"""
import argparse
import hashlib
import json
from pathlib import Path

from config import Config
from database.connection import get_db
from database.schema_readiness import SchemaReadinessError, check_schema, metadata_text


class MigrationError(RuntimeError):
    pass


MIGRATION = Path(__file__).with_name('migrations') / '020_otp_hash_storage.sql'
EXPECTED_SQL = 'ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(64) NOT NULL;'


def require_target(expected_host, expected_database):
    if Config.DB_BACKEND != 'mysql':
        raise MigrationError('This migration procedure supports MySQL only; use the existing PostgreSQL migrator for that backend.')
    if not expected_host or not expected_database or expected_host != Config.DB_HOST or expected_database != Config.DB_NAME:
        raise MigrationError('Expected host/database must exactly match the configured target; no connection was opened.')
    if Config.DB_HOST not in {'127.0.0.1', 'localhost', '::1'} and (
            not Config.DB_SSL_CA or not Path(Config.DB_SSL_CA).is_file()):
        raise MigrationError('Remote MySQL requires a valid approved DB_SSL_CA file before any migration/readiness connection.')


def _migration_source():
    text = MIGRATION.read_text(encoding='utf-8')
    sql = '\n'.join(line for line in text.splitlines() if not line.lstrip().startswith('--')).strip()
    if sql != EXPECTED_SQL:
        raise MigrationError('Migration 020 contents changed; this runner requires a new code review.')
    return sql, hashlib.sha256(text.encode()).hexdigest()


def _inspect(cursor):
    cursor.execute('SELECT DATABASE() AS selected_database')
    if metadata_text(cursor.fetchone()['selected_database']) != Config.DB_NAME:
        raise MigrationError('The connection selected an unexpected database.')
    cursor.execute('''SELECT c.DATA_TYPE AS data_type,c.CHARACTER_MAXIMUM_LENGTH AS width,
                      c.IS_NULLABLE AS nullable,c.COLUMN_DEFAULT AS column_default,
                      c.COLUMN_COMMENT AS column_comment,c.EXTRA AS extra,
                      c.CHARACTER_SET_NAME AS charset,c.COLLATION_NAME AS collation,
                      t.TABLE_COLLATION AS table_collation,t.ENGINE AS engine
                      FROM information_schema.COLUMNS c
                      JOIN information_schema.TABLES t ON t.TABLE_SCHEMA=c.TABLE_SCHEMA AND t.TABLE_NAME=c.TABLE_NAME
                      WHERE c.TABLE_SCHEMA=DATABASE() AND c.TABLE_NAME='otp_codes' AND c.COLUMN_NAME='code' ''')
    row = cursor.fetchone()
    if row is None:
        return {'action': 'blocked', 'reason': 'otp_codes.code is missing; baseline migrations require separate review.'}
    row = {key: metadata_text(value) if key not in {'column_default', 'column_comment'} else value
           for key, value in row.items()}
    # Never publish a default/comment's contents: they could contain private data.
    state = {'data_type': row['data_type'], 'width': row['width'], 'nullable': row['nullable'],
             'has_default': row['column_default'] is not None, 'has_comment': bool(row['column_comment']),
             'has_extra_attributes': bool(row['extra']), 'charset': row['charset'],
             'collation': row['collation'], 'table_collation': row['table_collation'], 'engine': row['engine']}
    if state['data_type'] not in {'varchar', 'char'} or state['nullable'] != 'NO' or state['engine'] != 'InnoDB':
        return {'action': 'blocked', 'reason': 'Unexpected type/nullability/engine; DBA review is required.', 'column': state}
    if int(state['width']) >= 64:
        return {'action': 'already_satisfied', 'reason': 'Existing character storage is >=64; it will never be shrunk.', 'column': state}
    if state['has_default'] or state['has_comment'] or state['has_extra_attributes'] or state['collation'] != state['table_collation']:
        return {'action': 'blocked', 'reason': 'Narrow column has custom attributes; raw MODIFY could discard them.', 'column': state}
    return {'action': 'widen', 'reason': 'Widen NOT NULL character storage to 64; table copy/metadata locking may be required.', 'column': state}


def _plan(cursor):
    _, checksum = _migration_source()
    payload = {'migration': '020_otp_hash_storage', 'target': {
        'host': Config.DB_HOST, 'port': Config.DB_PORT, 'database': Config.DB_NAME},
        'migration_sha256': checksum, **_inspect(cursor)}
    try:
        check_schema(allow_legacy_otp=True)
    except SchemaReadinessError as error:
        payload.update(action='blocked', reason=str(error))
    payload['approval_sha256'] = hashlib.sha256(json.dumps(payload, sort_keys=True).encode()).hexdigest()
    return payload


def plan_020(expected_host, expected_database):
    require_target(expected_host, expected_database)
    conn = get_db()
    if conn is None:
        raise MigrationError('Database unavailable; no migration was attempted.')
    try:
        with conn.cursor(dictionary=True, buffered=True) as cursor:
            return _plan(cursor)
    finally:
        conn.close()


def apply_020(expected_host, expected_database, approval_sha256, backup_confirmed=False, allow_table_copy=False):
    require_target(expected_host, expected_database)
    if not approval_sha256 or not backup_confirmed or not allow_table_copy:
        raise MigrationError('Apply requires the reviewed plan SHA, backup confirmation and table-copy/lock acknowledgement; no connection was opened.')
    conn = get_db()
    if conn is None:
        raise MigrationError('Database unavailable; no migration was attempted.')
    locked = False
    lock_name = 'schoolsync_migrate_' + hashlib.sha256(Config.DB_NAME.encode()).hexdigest()[:32]
    try:
        with conn.cursor(dictionary=True, buffered=True) as cursor:
            cursor.execute('SELECT GET_LOCK(%s,0) AS acquired', (lock_name,))
            locked = cursor.fetchone()['acquired'] == 1
            if not locked:
                raise MigrationError('Another migration runner holds the target lock; no changes attempted.')
            current = _plan(cursor)
            if current['approval_sha256'] != approval_sha256:
                raise MigrationError('The schema/target/migration plan changed. Review a new plan; no changes attempted.')
            if current['action'] == 'blocked':
                raise MigrationError('The reviewed definition is blocked: ' + current['reason'] + ' No changes attempted.')
            if current['action'] == 'already_satisfied':
                return {**current, 'status': 'unchanged'}
            cursor.execute('SET SESSION lock_wait_timeout=15')
            sql, _ = _migration_source()
            cursor.execute(sql)
            conn.commit()
            if _inspect(cursor)['action'] != 'already_satisfied':
                raise MigrationError('Migration postcondition failed; DDL may already have committed. Stop and review.')
            check_schema()
            return {**current, 'status': 'applied_and_verified'}
    finally:
        if locked:
            try:
                with conn.cursor() as cursor:
                    cursor.execute('SELECT RELEASE_LOCK(%s)', (lock_name,))
                    cursor.fetchone()
            finally:
                conn.close()
        else:
            conn.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=('check', 'plan', 'apply'))
    parser.add_argument('--expect-host', required=True)
    parser.add_argument('--expect-database', required=True)
    parser.add_argument('--approve-plan')
    parser.add_argument('--backup-confirmed', action='store_true')
    parser.add_argument('--allow-table-copy', action='store_true')
    args = parser.parse_args()
    try:
        require_target(args.expect_host, args.expect_database)
        if args.command == 'check':
            output = check_schema()
        elif args.command == 'plan':
            output = plan_020(args.expect_host, args.expect_database)
        else:
            output = apply_020(args.expect_host, args.expect_database, args.approve_plan,
                               args.backup_confirmed, args.allow_table_copy)
        print(json.dumps(output, sort_keys=True, indent=2))
        return 2 if output.get('action') == 'blocked' else 0
    except (MigrationError, SchemaReadinessError) as error:
        print(json.dumps({'status': 'failed', 'error': str(error)}))
        return 2
    except Exception:
        # Driver errors can contain usernames/SQL. DDL is not transactionally
        # reversible, so fail loudly but do not print sensitive diagnostics.
        print(json.dumps({'status': 'failed', 'error': 'Migration/readiness operation failed. DDL may have committed; review privately before retrying.'}))
        return 2


if __name__ == '__main__':
    raise SystemExit(main())
