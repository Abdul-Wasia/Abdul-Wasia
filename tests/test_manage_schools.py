import unittest
from datetime import date, timedelta
from unittest.mock import MagicMock, patch

from database import manage_schools


class ManageSchoolsTests(unittest.TestCase):
    def test_create_school_initializes_closed_admission_intake(self):
        connection = MagicMock()
        cursor = MagicMock()
        cursor.lastrowid = 24
        connection.cursor.return_value = cursor

        with patch.object(manage_schools, 'query', return_value=None), patch.object(
            manage_schools, 'get_db', return_value=connection
        ), patch.object(manage_schools, 'hash_password', return_value='hashed-password'):
            school_id = manage_schools.create_school(
                name='Example School',
                code='example01',
                admin_username='schooladmin',
                admin_password='synthetic-password',
                subscription_expires_on=date.today() + timedelta(days=14),
            )

        self.assertEqual(school_id, 24)
        school_sql, school_params = cursor.execute.call_args_list[0].args
        self.assertIn('subscription_expires_on', school_sql)
        self.assertEqual(school_params[2], date.today() + timedelta(days=14))
        intake_sql, intake_params = cursor.execute.call_args_list[1].args
        self.assertIn('INSERT INTO admission_intake (school_id, is_open)', intake_sql)
        self.assertIn('VALUES (%s, 0)', intake_sql)
        self.assertEqual(intake_params, (24,))
        connection.commit.assert_called_once_with()

    def test_create_super_admin_inserts_flagged_account(self):
        with patch.object(
            manage_schools, 'query',
            side_effect=[
                {'id': 1, 'name': 'Demo', 'code': 'DEMO'},  # first school lookup
                None,  # no existing username
                77,  # inserted user id
                1,  # inserted profile id
            ]
        ) as mocked_query, patch.object(
            manage_schools, 'hash_password', return_value='hashed-password'
        ):
            user_id = manage_schools.create_super_admin(
                username='PlatformOwner',
                password='synthetic-password',
                name='Platform Owner',
            )

        self.assertEqual(user_id, 77)
        insert_sql, insert_params = mocked_query.call_args_list[2].args
        self.assertIn('is_super_admin', insert_sql)
        self.assertIn("'IT_Admin'", insert_sql)
        self.assertEqual(insert_params, (1, 'PlatformOwner', 'hashed-password', None, None))

    def test_create_super_admin_promotes_existing_user(self):
        with patch.object(
            manage_schools, 'query',
            side_effect=[
                {'id': 1, 'name': 'Demo', 'code': 'DEMO'},  # first school lookup
                {'id': 93, 'school_id': 1, 'is_super_admin': 0},  # existing username
                0,  # update users
                {'id': 5},  # existing it_admins profile
                0,  # update profile
            ]
        ) as mocked_query, patch.object(
            manage_schools, 'hash_password', return_value='new-hash'
        ):
            user_id = manage_schools.create_super_admin(
                username='ExistingUser',
                password='new-password',
            )

        self.assertEqual(user_id, 93)
        update_sql, update_params = mocked_query.call_args_list[2].args
        self.assertIn('is_super_admin = 1', update_sql)
        self.assertEqual(update_params, ('new-hash', None, None, 93))


if __name__ == '__main__':
    unittest.main()
