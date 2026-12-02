"""Copy a quiescent SchoolSync MySQL snapshot into an EMPTY PostgreSQL database.

Requires explicit DB_BACKEND=postgresql. Never deletes or merges records.
"""
from datetime import datetime, timedelta
import sys
import mysql.connector
import psycopg
from psycopg import sql
from config import Config
from database.migrate_postgres import migrate


def pg_value(value):
    # mysql.connector represents TIME as timedelta, psycopg as time.
    if isinstance(value, timedelta):
        if not 0 <= value.total_seconds() < 86400:
            raise ValueError('Source contains a non-clock TIME.')
        return (datetime.min + value).time()
    return value


def copy_snapshot(source, dest):
    source.start_transaction(consistent_snapshot=True, isolation_level='REPEATABLE READ', readonly=True)
    with source.cursor() as cur, dest.transaction():
        if dest.execute('SELECT 1 FROM information_schema.tables WHERE table_schema=current_schema() LIMIT 1').fetchone():
            raise ValueError('Target must have an empty schema. Use a fresh database.')
        migrate(dest)
        dest.execute('SET CONSTRAINTS ALL DEFERRED')
        cur.execute('SHOW FULL TABLES')
        tables = {t for t, typ in cur.fetchall() if typ == 'BASE TABLE'}
        target = {r[0] for r in dest.execute("SELECT table_name FROM information_schema.tables WHERE table_schema=current_schema() AND table_type='BASE TABLE'")}
        optional = {'fee_charges','fee_payments','school_documents'}
        if tables - optional != target - optional - {'schoolsync_migrations'} or not tables <= target:
            raise ValueError('Source and target table sets differ. Resolve schema drift before import.')
        counts = {}
        for table in sorted(tables):
            ident = sql.Identifier(table)
            columns = list(dest.execute('''SELECT column_name, is_identity, data_type FROM information_schema.columns
                WHERE table_schema=current_schema() AND table_name=%s ORDER BY ordinal_position''', (table,)))
            names = [r[0] for r in columns]
            cur.execute(f'SHOW COLUMNS FROM `{table}`')
            if set(names) != {r[0] for r in cur.fetchall()}:
                raise ValueError(f'Column mismatch in {table}. Resolve schema drift before import.')
            cur.execute('SELECT ' + ','.join(f'`{n}`' for n in names) + f' FROM `{table}`')
            count = 0
            with dest.cursor().copy(sql.SQL('COPY {} ({}) FROM STDIN').format(ident, sql.SQL(',').join(map(sql.Identifier,names)))) as stream:
                while rows := cur.fetchmany(500):
                    for row in rows:
                        stream.write_row(tuple(map(pg_value, row)))
                    count += len(rows)
            if dest.execute(sql.SQL('SELECT COUNT(*) FROM {}').format(ident)).fetchone()[0] != count:
                raise ValueError(f'Row count mismatch in {table}.')
            for name, identity, _ in columns:
                if identity == 'YES':
                    cur.execute('SELECT auto_increment FROM information_schema.tables WHERE table_schema=database() AND table_name=%s',(table,))
                    next_id = cur.fetchone()[0] or 1
                    dest.execute(sql.SQL('SELECT setval(pg_get_serial_sequence(%s,%s),GREATEST(%s,COALESCE(MAX({}),0)+1),false) FROM {}').format(sql.Identifier(name),ident), (table,name,next_id))
            counts[table] = count
        dest.execute('SET CONSTRAINTS ALL IMMEDIATE')
        return counts


if __name__ == '__main__':
    if Config.DB_BACKEND != 'postgresql':
        sys.exit('Select DB_BACKEND=postgresql and set the empty target DATABASE_URL.')
    try:
        with mysql.connector.connect(host=Config.DB_HOST, port=Config.DB_PORT, database=Config.DB_NAME,
                                     user=Config.DB_USER, password=Config.DB_PASSWORD,
                                     **({'ssl_ca': Config.DB_SSL_CA, 'ssl_verify_cert': True,
                                         'ssl_verify_identity': True} if Config.DB_SSL_CA else {})) as source:
            with psycopg.connect(Config.DATABASE_URL) as dest:
                counts = copy_snapshot(source, dest)
        print(f'Copied and verified {sum(counts.values())} rows across {len(counts)} tables.')
    except ValueError as error:
        sys.exit(str(error))
    except (psycopg.Error, mysql.connector.Error) as error:
        sys.exit(f'Import failed ({type(error).__name__}); target transaction rolled back.')
