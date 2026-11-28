import unittest

from development_server import resolve_development_bind


class DevelopmentServerBindTests(unittest.TestCase):
    def test_defaults_to_loopback(self):
        self.assertEqual(resolve_development_bind(False, {}), ('127.0.0.1', False))

    def test_lan_mode_binds_only_to_configured_private_ipv4(self):
        host, lan_mode = resolve_development_bind(False, {
            'SCHOOLSYNC_LAN_MODE': 'true',
            'SCHOOLSYNC_LAN_HOST': '192.168.1.25',
        })

        self.assertEqual(host, '192.168.1.25')
        self.assertTrue(lan_mode)

    def test_lan_mode_rejects_debug_server(self):
        with self.assertRaisesRegex(RuntimeError, 'DEBUG=false'):
            resolve_development_bind(True, {
                'SCHOOLSYNC_LAN_MODE': '1',
                'SCHOOLSYNC_LAN_HOST': '192.168.1.25',
            })

    def test_lan_mode_requires_a_private_ipv4_address(self):
        for host in ('', 'localhost', '8.8.8.8', '127.0.0.1', '2001:db8::1'):
            with self.subTest(host=host), self.assertRaises(RuntimeError):
                resolve_development_bind(False, {
                    'SCHOOLSYNC_LAN_MODE': '1',
                    'SCHOOLSYNC_LAN_HOST': host,
                })


if __name__ == '__main__':
    unittest.main()
