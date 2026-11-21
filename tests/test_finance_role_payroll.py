import os
import unittest
from datetime import date, timedelta
from decimal import Decimal
from unittest.mock import patch

with patch.dict(os.environ, {'DEBUG': 'true', 'SECRET_KEY': 'finance-payroll-test-secret'}):
    with patch('database.connection.query'):
        import app as schoolsync_app

import routes.admin_routes as admin_routes
import routes.auth_routes as auth_routes
import routes.finance_routes as finance_routes
import routes.teacher_routes as teacher_routes
from database.connection import check_password, hash_password
from routes.role_access import ROLE_CHOICES, ROLE_DASHBOARDS, ROLE_ORDER


class FinanceRoleTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.app_query_patcher = patch.object(schoolsync_app, 'query', return_value=None)
        self.app_query_patcher.start()
        self.addCleanup(self.app_query_patcher.stop)
        self.client = schoolsync_app.app.test_client()
        with self.client.session_transaction() as session:
            session['_csrf_token'] = 'finance-test-csrf'

    def set_identity(self, role, user_id=31):
        with self.client.session_transaction() as session:
            session.update({
                'user_id': user_id,
                'user_type': role,
                'school_id': 3,
                '_csrf_token': 'finance-test-csrf',
            })

    def post_with_csrf(self, endpoint, data):
        return self.client.post(
            endpoint,
            data={**data, 'csrf_token': 'finance-test-csrf'}
        )

    def test_finance_is_a_selectable_role_with_its_own_dashboard(self):
        self.assertIn('Finance', ROLE_ORDER)
        self.assertEqual(ROLE_DASHBOARDS['Finance'], 'finance.dashboard')
        self.assertIn('Finance', [role['value'] for role in ROLE_CHOICES])

    def test_demo_finance_account_is_created_for_an_active_demo_school(self):
        calls = []
        user_lookups = 0

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            nonlocal user_lookups
            calls.append((sql, params))
            if 'FROM schools WHERE UPPER(code)' in sql:
                return {'id': 3}
            if 'SELECT id, user_type FROM users' in sql:
                user_lookups += 1
                if user_lookups == 1:
                    return None
                return {'id': 88, 'user_type': 'Finance'}
            return 1

        with patch.object(schoolsync_app, 'query', side_effect=fake_query):
            schoolsync_app.ensure_demo_finance_account()

        account_insert = next(
            (sql, params)
            for sql, params in calls
            if 'INSERT INTO users' in sql
        )
        self.assertEqual(account_insert[1][1], 'finance_user')
        self.assertIn("'Finance'", account_insert[0])
        self.assertTrue(check_password('finance123', account_insert[1][2]))
        self.assertTrue(any('INSERT IGNORE INTO finance_office' in sql for sql, _ in calls))
        self.assertTrue(any('INSERT IGNORE INTO user_roles' in sql for sql, _ in calls))

    def test_finance_demo_credentials_sign_into_the_finance_workspace(self):
        user = {
            'id': 88,
            'username': 'finance_user',
            'user_type': 'Finance',
            'password': hash_password('finance123'),
            'school_id': 3,
            'is_active': 1,
        }

        def fake_query(sql, params=None, fetch=False, fetch_one=False):
            if 'is_super_admin = 1' in sql:
                return None
            if 'FROM schools WHERE UPPER(code)' in sql:
                return {
                    'id': 3,
                    'code': 'DEMO',
                    'name': 'SchoolSync Demo',
                    'status': 'Active',
                    'subscription_expires_on': None,
                }
            if 'FROM users WHERE school_id = %s AND username = %s' in sql:
                return user
            if 'SELECT user_type FROM user_roles' in sql:
                return [{'user_type': 'Finance'}]
            if 'SELECT last_login FROM users' in sql:
                return None
            return 1

        with patch.object(auth_routes, 'query', side_effect=fake_query):
            response = self.post_with_csrf('/login', {
                'school_code': 'DEMO',
                'username': 'finance_user',
                'password': 'finance123',
            })

        self.assertEqual(response.status_code, 302)
        self.assertTrue(response.headers['Location'].endswith('/finance/dashboard'))
        with self.client.session_transaction() as session:
            self.assertEqual(session['user_type'], 'Finance')
            self.assertEqual(session['user_id'], 88)

    def test_faculty_advisor_cannot_open_finance_payroll(self):
        self.set_identity('FA')
        with patch.object(finance_routes, 'query') as finance_query:
            response = self.client.get('/finance/payroll')

        self.assertEqual(response.status_code, 302)
        finance_query.assert_not_called()

    def test_finance_dashboard_renders_its_fee_and_payroll_summary(self):
        self.set_identity('Finance')
        with patch.object(finance_routes, 'query', return_value={'count': 2, 'total': 125000}):
            response = self.client.get('/finance/dashboard')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Student Fees', response.data)
        self.assertIn(b'Teacher Payroll', response.data)

    def test_admin_can_create_a_finance_profile(self):
        self.set_identity('IT_Admin')
        writes = []

        def capture_account_writes(statements):
            writes.extend(
                (sql, params(88) if callable(params) else params)
                for sql, params in statements
            )
            return 88

        with patch.object(admin_routes, 'query', return_value=None), \
                patch.object(admin_routes, 'hash_password', return_value='hashed-password'), \
                patch.object(
                    admin_routes,
                    'transaction_with_insert_id',
                    side_effect=capture_account_writes,
                ), patch.object(admin_routes, 'log_activity'):
            response = self.post_with_csrf(
                '/admin/create-user',
                {
                    'username': 'finance-test',
                    'password': 'valid-test-password',
                    'user_type': 'Finance',
                    'name': 'Finance Officer',
                    'email': 'finance@example.test',
                    'phone': '555-0101',
                }
            )

        self.assertEqual(response.status_code, 200)
        self.assertIn('INSERT INTO finance_office', writes[1][0])
        self.assertEqual(writes[1][1], (3, 88, 'Finance Officer', '555-0101'))
        self.assertIn('INSERT INTO user_roles', writes[2][0])
        self.assertEqual(writes[2][1], (88, 3, 'Finance', 31))
        self.assertIn(b'Finance', response.data)

    def test_finance_fee_structure_rejects_a_grade_from_another_school(self):
        self.set_identity('Finance')
        with patch.object(finance_routes, 'query', return_value=None) as finance_query, \
                patch.object(finance_routes, 'transaction') as transaction_mock:
            response = self.post_with_csrf('/finance/fees/set-structure', {
                'grade_id': '77',
                'amount': '500',
            })

        self.assertEqual(response.status_code, 302)
        self.assertEqual(finance_query.call_args.args[1], (77, 3))
        transaction_mock.assert_not_called()

    def test_payroll_settings_reject_negative_salary(self):
        self.set_identity('Finance')
        with patch.object(finance_routes, 'query', return_value={'id': 42}), \
                patch.object(finance_routes, 'transaction') as transaction_mock:
            response = self.post_with_csrf('/finance/teachers/42/payroll-settings', {
                'employment_type': 'Permanent',
                'monthly_salary': '-10',
                'annual_leave_days': '20',
                'deduction_basis': 'PerDay',
                'working_days_per_month': '22',
            })

        self.assertEqual(response.status_code, 302)
        transaction_mock.assert_not_called()

    def test_teacher_can_submit_a_future_half_day_leave_request(self):
        self.set_identity('Teacher', user_id=42)
        writes = []
        leave_date = date.today() + timedelta(days=8)
        while leave_date.weekday() == 6:
            leave_date += timedelta(days=1)
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 9, 'name': 'Teacher Name'}), \
                patch.object(teacher_routes, 'query', side_effect=[
                    None,
                    [{'id': 31}],
                    None,
                ]) as teacher_query, \
                patch.object(
                    teacher_routes,
                    'transaction_with_insert_id',
                    side_effect=lambda statements, require_affected_rows=False: (
                        writes.extend(statements) or 101
                    ),
                ), patch.object(teacher_routes, 'log_activity'):
            response = self.post_with_csrf('/teacher/my-leave', {
                'leave_date': leave_date.isoformat(),
                'leave_type': 'HalfDay',
                'reason': 'Medical appointment',
            })

        self.assertEqual(response.status_code, 302)
        self.assertIn('INSERT INTO teacher_leave_requests', writes[0][0])
        self.assertEqual(writes[0][1][1], 'HalfDay')
        self.assertEqual(teacher_query.call_count, 3)


class LeaveDeductionTests(unittest.TestCase):
    def setUp(self):
        schoolsync_app.app.config['TESTING'] = True
        self.app_query_patcher = patch.object(schoolsync_app, 'query', return_value=None)
        self.app_query_patcher.start()
        self.addCleanup(self.app_query_patcher.stop)
        self.client = schoolsync_app.app.test_client()
        with self.client.session_transaction() as session:
            session['_csrf_token'] = 'finance-test-csrf'

    def set_identity(self, role, user_id=31):
        with self.client.session_transaction() as session:
            session.update({
                'user_id': user_id,
                'user_type': role,
                'school_id': 3,
                '_csrf_token': 'finance-test-csrf',
            })

    def post_with_csrf(self, endpoint, data):
        return self.client.post(
            endpoint,
            data={**data, 'csrf_token': 'finance-test-csrf'}
        )

    def test_daily_and_half_day_methods_charge_only_leave_beyond_allowance(self):
        records = [
            {'leave_date': date(2026, 1, 1), 'leave_type': 'FullDay'},
            {'leave_date': date(2026, 1, 2), 'leave_type': 'HalfDay'},
            {'leave_date': date(2026, 1, 3), 'leave_type': 'FullDay'},
        ]
        daily = finance_routes.calculate_leave_deduction(
            records, 1, 'PerDay', Decimal('2200'), 22, {},
            date(2026, 1, 1), date(2026, 1, 31)
        )
        half_day = finance_routes.calculate_leave_deduction(
            records, 1, 'PerHalfDay', Decimal('2200'), 22, {},
            date(2026, 1, 1), date(2026, 1, 31)
        )

        self.assertEqual(daily['year_to_date_leave_days'], Decimal('2.5'))
        self.assertEqual(daily['excess_leave_days'], Decimal('1.5'))
        self.assertEqual(daily['deduction_amount'], Decimal('150.00'))
        self.assertEqual(half_day['deduction_amount'], Decimal('150.00'))

    def test_per_class_method_uses_scheduled_classes_for_the_payroll_month(self):
        records = [
            {'leave_date': date(2026, 1, 1), 'leave_type': 'FullDay'},
            {'leave_date': date(2026, 1, 2), 'leave_type': 'HalfDay'},
            {'leave_date': date(2026, 1, 3), 'leave_type': 'FullDay'},
        ]
        result = finance_routes.calculate_leave_deduction(
            records,
            1,
            'PerClass',
            Decimal('2700'),
            22,
            {0: 1, 1: 1, 2: 1, 3: 1, 4: 1, 5: 1},
            date(2026, 1, 1),
            date(2026, 1, 31)
        )

        self.assertEqual(result['classes_missed'], Decimal('1.5'))
        self.assertEqual(result['scheduled_classes'], 27)
        self.assertEqual(result['deduction_amount'], Decimal('150.00'))

    def test_fa_attendance_uses_allowance_without_double_counting_leave(self):
        leave_records = [
            {'leave_date': date(2026, 1, 1), 'leave_type': 'FullDay'},
            {'leave_date': date(2026, 1, 2), 'leave_type': 'HalfDay'},
        ]
        attendance_records = [
            {'date': date(2026, 1, 1), 'status': 'Absent'},
            {'date': date(2026, 1, 2), 'status': 'Leave'},
            {'date': date(2026, 1, 3), 'status': 'Late'},
            {'date': date(2026, 1, 4), 'status': 'Present'},
        ]

        result = finance_routes.calculate_leave_deduction(
            leave_records, 1, 'PerDay', Decimal('2200'), 22, {},
            date(2026, 1, 1), date(2026, 1, 31), attendance_records
        )

        self.assertEqual(result['year_to_date_leave_days'], Decimal('1.5'))
        self.assertEqual(result['excess_leave_days'], Decimal('0.5'))
        self.assertEqual(result['excess_attendance_days'], Decimal('0.5'))
        self.assertEqual(result['excess_approved_leave_days'], Decimal('0'))
        self.assertEqual(result['attendance_deduction_amount'], Decimal('50.00'))
        self.assertEqual(result['approved_leave_deduction_amount'], Decimal('0.00'))
        self.assertEqual(result['deduction_amount'], Decimal('50.00'))
        self.assertEqual(result['attendance_present_days'], 1)
        self.assertEqual(result['attendance_absent_days'], 1)
        self.assertEqual(result['attendance_late_days'], 1)
        self.assertEqual(result['attendance_leave_days'], 1)

    def test_per_class_method_counts_all_scheduled_classes_on_an_excess_absence(self):
        result = finance_routes.calculate_leave_deduction(
            [], 0, 'PerClass', Decimal('2700'), 22,
            {0: 1, 1: 1, 2: 1, 3: 1, 4: 1, 5: 1},
            date(2026, 1, 1), date(2026, 1, 31),
            [{'date': date(2026, 1, 1), 'status': 'Absent'}]
        )

        self.assertEqual(result['classes_missed'], Decimal('1'))
        self.assertEqual(result['attendance_deduction_amount'], Decimal('100.00'))
        self.assertEqual(result['approved_leave_deduction_amount'], Decimal('0.00'))
        self.assertEqual(result['deduction_amount'], Decimal('100.00'))

    def test_finalized_payroll_persists_attendance_breakdown(self):
        self.set_identity('Finance')
        teacher = {
            'id': 42,
            'name': 'Teacher Name',
            'subject': 'Math',
            'payroll_profile_id': 12,
            'employment_type': 'Permanent',
            'monthly_salary': Decimal('2200'),
            'annual_leave_days': 1,
            'deduction_basis': 'PerDay',
            'working_days_per_month': 22,
        }
        query_results = [
            None,
            [teacher],
            [
                {'teacher_id': 42, 'leave_date': date(2026, 1, 1), 'leave_type': 'FullDay'},
                {'teacher_id': 42, 'leave_date': date(2026, 1, 2), 'leave_type': 'HalfDay'},
            ],
            [
                {'teacher_id': 42, 'date': date(2026, 1, 1), 'status': 'Absent'},
                {'teacher_id': 42, 'date': date(2026, 1, 2), 'status': 'Leave'},
                {'teacher_id': 42, 'date': date(2026, 1, 3), 'status': 'Late'},
            ],
            [],
        ]
        saved_writes = []

        def capture_payroll(writes, require_affected_rows=False):
            for sql, params in writes:
                saved_writes.append((sql, params(55) if callable(params) else params))
            return 55

        with patch.object(finance_routes, 'query', side_effect=query_results), \
                patch.object(finance_routes, 'transaction_with_insert_id', side_effect=capture_payroll), \
                patch.object(finance_routes, 'log_activity'):
            response = self.post_with_csrf('/finance/payroll/run', {'month_year': '2026-01'})

        self.assertEqual(response.status_code, 302)
        item_sql, item_params = saved_writes[1]
        self.assertIn('attendance_present_days', item_sql)
        self.assertIn('attendance_deduction_amount', item_sql)
        self.assertEqual(item_params[1], 42)
        self.assertEqual(item_params[-4], Decimal('0.5'))
        self.assertEqual(item_params[-2], Decimal('50.00'))
        self.assertEqual(item_params[-1], Decimal('0.00'))

    def test_teacher_salary_slips_are_scoped_to_the_signed_in_teacher(self):
        self.set_identity('Teacher', user_id=42)
        salary_item = {
            'id': 101,
            'teacher_name': 'Teacher Name',
            'month_year': '2026-01',
            'created_at': None,
            'monthly_salary': Decimal('2200'),
            'employment_type': 'Permanent',
            'annual_leave_days': 20,
            'leave_used_days': Decimal('2'),
            'excess_leave_days': Decimal('0'),
            'classes_missed': Decimal('0'),
            'deduction_basis': 'PerDay',
            'deduction_amount': Decimal('0'),
            'net_salary': Decimal('2200'),
            'attendance_present_days': 20,
            'attendance_absent_days': 1,
            'attendance_late_days': 1,
            'attendance_leave_days': 1,
            'attendance_deduction_amount': Decimal('0'),
            'approved_leave_deduction_amount': Decimal('0'),
        }
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 9, 'name': 'Teacher Name'}), \
                patch.object(teacher_routes, 'query', return_value=salary_item) as teacher_query:
            response = self.client.get('/teacher/my-salary/2026-01')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'Finalized salary summary', response.data)
        self.assertEqual(
            teacher_query.call_args.args[1],
            (9, 42, '2026-01', 3, 3)
        )
        self.assertIn('pi.teacher_id = %s AND t.user_id = %s', teacher_query.call_args.args[0])

    def test_teacher_can_list_only_own_finalized_salary_slips(self):
        self.set_identity('Teacher', user_id=42)
        salary_item = {
            'month_year': '2026-01',
            'monthly_salary': Decimal('2200'),
            'leave_used_days': Decimal('2'),
            'annual_leave_days': 20,
            'attendance_present_days': 20,
            'attendance_absent_days': 1,
            'attendance_late_days': 0,
            'attendance_leave_days': 1,
            'deduction_amount': Decimal('100'),
            'net_salary': Decimal('2100'),
        }
        with patch.object(teacher_routes, 'get_teacher_id', return_value={'id': 9, 'name': 'Teacher Name'}), \
                patch.object(teacher_routes, 'query', return_value=[salary_item]) as teacher_query:
            response = self.client.get('/teacher/my-salary')

        self.assertEqual(response.status_code, 200)
        self.assertIn(b'2026-01', response.data)
        self.assertIn(b'View slip', response.data)
        self.assertEqual(teacher_query.call_args.args[1], (9, 42, 3, 3))
        self.assertIn('t.user_id = %s', teacher_query.call_args.args[0])

    def test_finance_can_open_school_scoped_salary_slip(self):
        self.set_identity('Finance')
        salary_item = {
            'teacher_name': 'Teacher Name',
            'month_year': '2026-01',
            'created_at': None,
            'monthly_salary': Decimal('2200'),
            'employment_type': 'Permanent',
            'annual_leave_days': 20,
            'leave_used_days': Decimal('0'),
            'excess_leave_days': Decimal('0'),
            'classes_missed': Decimal('0'),
            'deduction_basis': 'PerDay',
            'deduction_amount': Decimal('0'),
            'net_salary': Decimal('2200'),
            'attendance_present_days': 20,
            'attendance_absent_days': 0,
            'attendance_late_days': 0,
            'attendance_leave_days': 0,
            'attendance_deduction_amount': Decimal('0'),
            'approved_leave_deduction_amount': Decimal('0'),
        }
        with patch.object(finance_routes, 'query', return_value=salary_item) as finance_query:
            response = self.client.get('/finance/payroll/slip/9/2026-01')

        self.assertEqual(response.status_code, 200)
        self.assertEqual(finance_query.call_args.args[1], (9, 3, '2026-01'))
        self.assertIn('pr.school_id = %s', finance_query.call_args.args[0])


if __name__ == '__main__':
    unittest.main()
