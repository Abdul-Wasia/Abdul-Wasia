import 'package:flutter_test/flutter_test.dart';
import 'package:schoolsync_flutter/screens/server_connect_screen.dart';

void main() {
  test('accepts private IPv4 addresses for a local HTTP server', () {
    expect(validateSchoolServerUrl('https://school.example.org'), isNull);
    expect(validateSchoolServerUrl('http://192.168.1.25:5000'), isNull);
    expect(validateSchoolServerUrl('http://10.0.0.8:5000'), isNull);
    expect(validateSchoolServerUrl('http://172.20.1.4:5000'), isNull);
  });

  test('rejects loopback and public IPs for an HTTP connection', () {
    expect(validateSchoolServerUrl('http://127.0.0.1:5000'), isNotNull);
    expect(validateSchoolServerUrl('http://8.8.8.8:5000'), isNotNull);
  });

  test('rejects malformed or incomplete server URLs', () {
    expect(validateSchoolServerUrl('192.168.1.25:5000'), isNotNull);
    expect(validateSchoolServerUrl('http://'), isNotNull);
  });
}
