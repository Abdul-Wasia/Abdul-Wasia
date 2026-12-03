"""Offline CI secret gate: compare exact reviewed baseline, reject new findings.

High-confidence provider/private-key detectors never inherit a baseline allowance.
One reviewed AWS-pattern collision in an exact upstream vendor blob is bound to
its full SHA-256; changing that blob or detector type removes the exception.
Known demo/test keyword findings are accepted only at the same path/fingerprint
as the immutable reviewed f9508b8 tree. No values are printed or verified online.
"""
import argparse
import hashlib
from pathlib import Path
import subprocess
import tempfile
from unittest.mock import patch

from detect_secrets.core.scan import scan_file, scan_line
from detect_secrets.settings import default_settings


ROOT = Path(__file__).resolve().parents[1]
BASELINE = 'f9508b80736cc9d9efac208483359c12bab71b4d'
LOW_CONFIDENCE = {'Secret Keyword', 'Hex High Entropy String', 'Base64 High Entropy String', 'Basic Auth Credentials'}
VENDOR_SHA256 = 'e87e550794322e574a1fda0c1549a3c70dae5a93d9113417a429016838eab8cb'


def reviewed_vendor_finding(entry, digest):
    return entry[0] == 'static/js/vendor/html2canvas.min.js' and entry[1] == 'AWS Access Key' and digest == VENDOR_SHA256


def git(*args):
    return subprocess.run(['git', *args], cwd=ROOT, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


def inventory(revision):
    return git('ls-tree', '-r', '--name-only', revision).decode().splitlines()


def scan(revision, scratch):
    findings = set()
    for name in inventory(revision):
        blob = git('show', f'{revision}:{name}')
        if b'\0' in blob:
            continue
        target = scratch / Path(name).name
        target.write_bytes(blob)
        for secret in scan_file(str(target)):
            findings.add((name, secret.type, secret.secret_hash))
        target.unlink()
    return findings


def forbidden_material(name):
    path = Path(name)
    return (path.name == '.env' or path.name.startswith('.env.') and path.name != '.env.example'
            or path.name == 'key.properties' or path.suffix.lower() in {'.pem', '.key', '.pfx', '.p12', '.jks', '.keystore'})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--revision', default='HEAD')
    args = parser.parse_args()
    if any(forbidden_material(name) for name in inventory(args.revision)):
        raise SystemExit('Secret gate rejected environment/signing/key material in the committed tree (values redacted).')
    with tempfile.TemporaryDirectory(prefix='schoolsync_ci_secrets_') as directory, default_settings() as settings, patch(
            'socket.socket.connect', side_effect=RuntimeError('Network secret verification is disabled')):
        settings.disable_filters('detect_secrets.filters.allowlist.is_line_allowlisted', 'detect_secrets.filters.common.is_invalid_file')
        probe = 'pass' + 'word = "' + ('SyntheticScanner' + 'SelfCheck47!') + '"'
        if not list(scan_line(probe)):
            raise SystemExit('Secret detector self-check failed; a clean scan cannot be claimed.')
        scratch = Path(directory)
        baseline = scan(BASELINE, scratch)
        current = scan(args.revision, scratch)
    # One explicitly reviewed scanner self-test; no wildcard allowance for tests.
    self_check = ('deployment/scan_commits.py', 'Secret Keyword',
                  hashlib.sha1(('SyntheticScanner' + 'SelfCheck47!').encode()).hexdigest())
    baseline_revision = ('deployment/check_secrets.py', 'Hex High Entropy String', hashlib.sha1(BASELINE.encode()).hexdigest())
    vendor_revision = ('deployment/check_secrets.py', 'Hex High Entropy String', hashlib.sha1(VENDOR_SHA256.encode()).hexdigest())
    reviewed_exceptions = {self_check, baseline_revision, vendor_revision}  # Synthetic probe / public revision checksums only.
    vendor_digest = hashlib.sha256(git('show', f'{args.revision}:static/js/vendor/html2canvas.min.js')).hexdigest()
    rejected = {entry for entry in current if not reviewed_vendor_finding(entry, vendor_digest)
                and (entry[1] not in LOW_CONFIDENCE or entry not in baseline | reviewed_exceptions)}
    for name, detector, _ in sorted(rejected):
        print(f'REVIEW REQUIRED (redacted): {name} [{detector}]')
    if rejected:
        raise SystemExit('New/high-confidence secret candidates require review before a release.')
    print(f'Secret gate passed: {len(current)} exact reviewed baseline/metadata/self-test/vendor candidates; no unreviewed provider/private-key findings.')


if __name__ == '__main__':
    main()
