"""Offline detect-secrets scan of committed Git trees; output never contains values.

Install detect-secrets==1.5.0 into an isolated tools directory, then pass
--tools-path and a --report path under the approved temporary directory.
This script does not import Flask, read .env, contact providers or rewrite Git.
"""
import argparse
from collections import Counter
import importlib.metadata
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
TEMP = Path(r'C:\Users\ASIANC~1\AppData\Local\Temp\opencode').resolve()


def git(*args):
    return subprocess.run(['git', *args], cwd=ROOT, check=True,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


def hint(secret, filename, line):
    value = secret.secret_value
    if filename.endswith('.lock'):
        return 'lockfile-metadata-review'
    if len(value) == 64 and all(c in '0123456789abcdefABCDEF' for c in value) and any(
            word in line.lower() for word in ('sha256', 'sha-256', 'digest')):
        return 'artifact-fingerprint-review'
    if any(word in value.upper() for word in ('YOUR_PRIVATE_', 'YOUR_API_', 'EXAMPLE_', 'PLACEHOLDER')):
        return 'example-placeholder-review'
    if value.startswith(('$2b$', '$2a$', '$2y$')):
        return 'stored-password-hash-review'
    if (filename.startswith('tests/') or '/test/' in filename) and any(
            word in value.lower() for word in ('test', 'dummy', 'synthetic', 'private-code', 'not-persisted')):
        return 'synthetic-test-literal-review'
    return 'review-required'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--tools-path')
    parser.add_argument('--report')
    parser.add_argument('--summarize-report', help='Print path/type counts from an existing redacted report, never values.')
    parser.add_argument('--revisions', nargs='+', default=['39f837e', '270a724', 'HEAD'])
    args = parser.parse_args()
    if args.summarize_report:
        source = Path(args.summarize_report).resolve()
        if not source.is_relative_to(TEMP):
            parser.error('Summary input must be in the approved temporary directory.')
        data = json.loads(source.read_text(encoding='utf-8'))
        print(json.dumps({'per_revision': dict(Counter(f['commit'][:7] for f in data['findings'])),
                          'detectors': dict(Counter(f['detector'] for f in data['findings'])),
                          'paths': dict(sorted(Counter(f['path'] for f in data['findings']).items())),
                          'unique_path_fingerprints': len({(f['path'], f['fingerprint']) for f in data['findings']})}, indent=2))
        return 0
    if not args.tools_path or not args.report:
        parser.error('--tools-path and --report are required for scanning.')
    report_path = Path(args.report).resolve()
    if not report_path.is_relative_to(TEMP) or not report_path.parent.is_dir():
        parser.error('Report must be inside the existing approved temporary directory.')
    sys.path.insert(0, args.tools_path)
    from detect_secrets.core.scan import scan_file, scan_line
    from detect_secrets.settings import default_settings

    result = {'scanner': 'detect-secrets', 'version': importlib.metadata.version('detect-secrets'),
              'network_verification': False, 'scope': 'Full text blobs at each requested commit, not the local working tree',
              'revisions': [], 'findings': []}
    cache = {}
    with patch('socket.socket.connect', side_effect=RuntimeError('Network verification disabled')), default_settings() as settings:
        settings.disable_filters('detect_secrets.filters.allowlist.is_line_allowlisted',
                                 'detect_secrets.filters.common.is_invalid_file')
        if not list(scan_line('password = "SyntheticScannerSelfCheck47!"')):
            raise RuntimeError('Scanner self-check failed; results must not be treated as clean.')
        result['self_check'] = 'passed'
        with tempfile.TemporaryDirectory(prefix='schoolsync_secret_scan_', dir=TEMP) as directory:
            scratch = Path(directory)
            for ref in args.revisions:
                revision = git('rev-parse', '--verify', ref + '^{commit}').decode().strip()
                count = Counter()
                for record in git('ls-tree', '-rz', revision).split(b'\0'):
                    if not record:
                        continue
                    metadata, path = record.split(b'\t', 1)
                    _, kind, oid = metadata.decode().split()
                    if kind != 'blob':
                        continue
                    filename = path.decode('utf-8', errors='replace')
                    key = (oid, filename)
                    if key not in cache:
                        blob = git('cat-file', 'blob', oid)
                        if b'\0' in blob:
                            cache[key] = ('binary', [])
                        else:
                            text = blob.decode('utf-8', errors='replace')
                            target = scratch / Path(filename).name
                            target.write_text(text, encoding='utf-8')
                            lines = text.splitlines()
                            findings = []
                            for secret in scan_file(str(target)):
                                line = lines[secret.line_number - 1] if 0 < secret.line_number <= len(lines) else ''
                                findings.append({'path': filename, 'line': secret.line_number,
                                                 'detector': secret.type, 'fingerprint': secret.secret_hash,
                                                 'triage_hint': hint(secret, filename, line)})
                            target.unlink()
                            cache[key] = ('text', findings)
                    category, findings = cache[key]
                    count[category] += 1
                    for finding in findings:
                        result['findings'].append({'commit': revision, **finding})
                result['revisions'].append({'commit': revision, 'requested': ref,
                                            'text_blobs_scanned': count['text'], 'binary_blobs_not_scanned': count['binary']})
    result['finding_count'] = len(result['findings'])
    report_path.write_text(json.dumps(result, indent=2), encoding='utf-8')
    print(json.dumps({'scanner': result['scanner'], 'version': result['version'],
                      'self_check': result['self_check'], 'revisions': result['revisions'],
                      'finding_count': result['finding_count'],
                      'triage_hints': dict(Counter(f['triage_hint'] for f in result['findings'])),
                      'redacted_report': str(report_path)}, indent=2))
    return 1 if result['findings'] else 0


if __name__ == '__main__':
    raise SystemExit(main())
