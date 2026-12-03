r"""Run mobile integration tests on a temporary, loopback-only MySQL server.

Usage: .venv\Scripts\python.exe tests/run_mobile_checks.py
Needs MySQL Server binaries, not a running service or production credentials.
"""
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


def main():
    binary = Path(os.environ.get('SCHOOLSYNC_TEST_MYSQLD', r'C:\Program Files\MySQL\MySQL Server 8.0\bin\mysqld.exe'))
    if not binary.is_file():
        raise SystemExit('Set SCHOOLSYNC_TEST_MYSQLD to a local MySQL server executable.')
    temp_root = Path(r'C:\Users\ASIANC~1\AppData\Local\Temp\opencode')
    if not temp_root.is_dir():
        raise SystemExit('Approved temporary directory is missing.')
    with socket.socket() as sock:
        sock.bind(('127.0.0.1', 0))
        port = sock.getsockname()[1]
    with tempfile.TemporaryDirectory(prefix='schoolsync_mysql_', dir=temp_root) as directory:
        root = Path(directory)
        data = root / 'data'
        subprocess.run([str(binary), '--no-defaults', '--initialize-insecure', f'--datadir={data}'], check=True, capture_output=True)
        server = subprocess.Popen([str(binary), '--no-defaults', f'--datadir={data}',
                                   '--bind-address=127.0.0.1', f'--port={port}', '--mysqlx=OFF',
                                   '--skip-log-bin', '--console'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            import mysql.connector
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
            os.environ.update(DB_BACKEND='mysql', DB_HOST='127.0.0.1', DB_PORT=str(port),
                              DB_USER='root', DB_PASSWORD='', DB_NAME='schoolsync_mobile_test', DB_SSL_CA='',
                              DEBUG='true', SECRET_KEY=secrets.token_urlsafe(48),
                              SCHOOLSYNC_MOBILE_DB_TEST='1', SCHOOLSYNC_DEMO_DB_TEST='1')
            sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
            sys.path.insert(0, str(Path(__file__).resolve().parent))
            from database.connection import get_db
            from database.hosted_demo import initialize
            with get_db() as conn, conn.cursor() as cursor:
                initialize(cursor)
                # Exercise the additive upgrade from the original six-digit
                # column, rather than only testing the corrected fresh schema.
                cursor.execute('ALTER TABLE otp_codes MODIFY COLUMN code VARCHAR(6) NOT NULL')
                conn.commit()
            import app
            app.app.config.update(TESTING=True)
            loader = unittest.TestLoader()
            integration = unittest.TestSuite(loader.loadTestsFromName(m) for m in ('test_mobile_api', 'test_hosted_demo'))
            integration_result = unittest.TextTestRunner(verbosity=2).run(integration)
            suite = unittest.TestSuite()
            for module in ('test_phase2_security',
                           'test_phase3_security', 'test_phase4_workflows', 'test_phase5_admissions',
                           'test_auth_tenant_recovery', 'test_multi_role_access',
                           'test_admission_school_isolation', 'test_student_teacher_tenant_scope',
                           'test_tenant_route_hardening', 'test_fa_gr_tenant_scope',
                           'test_finance_role_payroll', 'test_ai_security_and_reliability'):
                suite.addTests(loader.loadTestsFromName(module))
            # Older unit fixtures mock their module's query but leave the shared
            # audit writer real (with synthetic FK IDs). Keep that audit writer
            # isolated; tests mocking it explicitly still override this patch.
            with patch('routes.auth_routes.query', return_value=None):
                result = unittest.TextTestRunner(verbosity=2).run(suite)
            return 0 if result.wasSuccessful() and integration_result.wasSuccessful() else 1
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
