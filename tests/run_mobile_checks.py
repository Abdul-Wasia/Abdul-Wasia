r"""Isolated SchoolSync SQL/security checks, never a production test runner.

Local: python tests/run_mobile_checks.py --predeployment
CI:    SCHOOLSYNC_CI_DISPOSABLE=1 plus --existing-local-server on an EMPTY,
       loopback-only schoolsync_mobile_test database supplied by a CI service.
"""
import argparse
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch


def run_checks(host, port, user, password, predeployment):
    # Set every target value before importing Config/Flask (dotenv never wins).
    os.environ.update(DB_BACKEND='mysql', DATABASE_URL='', DB_HOST=host, DB_PORT=str(port),
                      DB_USER=user, DB_PASSWORD=password, DB_NAME='schoolsync_mobile_test', DB_SSL_CA='',
                      DEBUG='true', SECRET_KEY=secrets.token_urlsafe(48),
                      SCHOOLSYNC_MOBILE_DB_TEST='1', SCHOOLSYNC_DEMO_DB_TEST='1', SCHOOLSYNC_RELEASE_DB_TEST='1')
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from database.connection import get_db
    from database.hosted_demo import initialize
    with get_db() as conn, conn.cursor() as cursor:
        cursor.execute('SHOW TABLES')
        if cursor.fetchall():
            raise RuntimeError('Disposable test database must be empty. Existing tables will NOT be deleted/reset.')
        initialize(cursor)
        conn.commit()
    import app
    # Explicit, loopback/test-name-guarded legacy fixture preparation; no worker
    # import runs this. Production upgrades never use this broad initializer.
    app.ensure_schema()
    with get_db() as conn, conn.cursor() as cursor:
        cursor.execute('ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(6) NOT NULL')
        conn.commit()
    from database.migrate import plan_020, apply_020
    plan = plan_020(host, 'schoolsync_mobile_test')
    if plan['action'] == 'blocked':
        raise RuntimeError('Disposable fixture migration prerequisites failed: ' + plan['reason'])
    apply_020(host, 'schoolsync_mobile_test', plan['approval_sha256'], backup_confirmed=True, allow_table_copy=True)
    app.verify_runtime_schema(force=True)
    app.app.config['TESTING'] = True
    loader = unittest.TestLoader()
    modules = ['test_mobile_api', 'test_hosted_demo', 'test_release_safety']
    if predeployment:
        modules.append('test_predeployment_verification')
    integration = unittest.TestSuite(loader.loadTestsFromName(m) for m in modules)
    first = unittest.TextTestRunner(verbosity=2).run(integration)
    suite = unittest.TestSuite()
    for module in ('test_phase2_security', 'test_phase3_security', 'test_phase4_workflows',
                   'test_phase5_admissions', 'test_auth_tenant_recovery', 'test_multi_role_access',
                   'test_admission_school_isolation', 'test_student_teacher_tenant_scope',
                   'test_tenant_route_hardening', 'test_fa_gr_tenant_scope',
                   'test_finance_role_payroll', 'test_ai_security_and_reliability'):
        suite.addTests(loader.loadTestsFromName(module))
    # Old mocked fixtures use synthetic audit FK IDs. Actual integration above
    # retains real audit writes; only those older unit suites isolate the writer.
    with patch('routes.auth_routes.query', return_value=None):
        second = unittest.TextTestRunner(verbosity=2).run(suite)
    return 0 if first.wasSuccessful() and second.wasSuccessful() else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--predeployment', action='store_true')
    parser.add_argument('--existing-local-server', action='store_true')
    args = parser.parse_args()
    if args.existing_local_server:
        host = os.environ.get('DB_HOST', '')
        if (os.environ.get('SCHOOLSYNC_CI_DISPOSABLE') != '1'
                or host not in {'127.0.0.1', 'localhost', '::1'}
                or os.environ.get('DB_NAME') != 'schoolsync_mobile_test'):
            parser.error('CI mode requires explicit disposable acknowledgement, loopback host and exact test database name.')
        return run_checks(host, int(os.environ['DB_PORT']), os.environ['DB_USER'],
                          os.environ['DB_PASSWORD'], args.predeployment)

    binary = Path(os.environ.get('SCHOOLSYNC_TEST_MYSQLD', r'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe'))
    if not binary.is_file():
        parser.error('Set SCHOOLSYNC_TEST_MYSQLD to a local server executable, or use the guarded CI service mode.')
    temp_root = Path(r'C:\Users\ASIANC~1\AppData\Local\Temp\opencode') if os.name == 'nt' else Path(tempfile.gettempdir())
    if not temp_root.is_dir():
        parser.error('Approved temporary parent directory is missing.')
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    with tempfile.TemporaryDirectory(prefix='schoolsync_mysql_', dir=temp_root) as directory:
        data = Path(directory) / 'data'
        subprocess.run([str(binary), '--no-defaults', '--initialize-insecure', f'--datadir={data}'],
                       check=True, capture_output=True)
        server = subprocess.Popen([str(binary), '--no-defaults', f'--datadir={data}',
                                   '--bind-address=127.0.0.1', f'--port={port}', '--mysqlx=OFF',
                                   '--skip-log-bin', '--console'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        import mysql.connector
        try:
            for _ in range(100):
                try:
                    control = mysql.connector.connect(host='127.0.0.1', port=port, user='root', password='')
                    break
                except mysql.connector.Error:
                    if server.poll() is not None:
                        raise RuntimeError('Disposable MySQL failed to start.')
                    time.sleep(.2)
            else:
                raise RuntimeError('Disposable MySQL startup timed out.')
            with control.cursor() as cursor:
                cursor.execute('CREATE DATABASE schoolsync_mobile_test CHARACTER SET utf8mb4')
            control.close()
            return run_checks('127.0.0.1', port, 'root', '', args.predeployment)
        finally:
            try:
                shutdown = mysql.connector.connect(host='127.0.0.1', port=port, user='root', password='')
                with shutdown.cursor() as cursor:
                    cursor.execute('SHUTDOWN')
                shutdown.close()
            except mysql.connector.Error:
                server.terminate()
            try:
                server.wait(timeout=15)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait(timeout=10)
            time.sleep(2)


if __name__ == '__main__':
    raise SystemExit(main())
