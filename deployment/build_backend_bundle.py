"""Build only committed backend runtime files; no local files or data dumps."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import zipfile


ROOT = Path(__file__).resolve().parents[1]
ROOT_FILES = {'app.py', 'config.py', 'wsgi.py', 'development_server.py', 'requirements.txt'}
DB_FILES = {'database/__init__.py', 'database/connection.py', 'database/pg_adapter.py',
            'database/manage_schools.py', 'database/schema_readiness.py', 'database/migrate.py',
            'database/migrations/020_otp_hash_storage.sql'}


def allowed_path(name):
    if '\\' in name or ':' in name or name.startswith('/'):
        return False
    path = Path(name)
    if any(part.startswith('.') or part == '__pycache__' for part in path.parts):
        return False
    if name in ROOT_FILES or name in DB_FILES:
        return True
    if path.suffix.lower() in {'.pem', '.key', '.pfx', '.p12', '.jks', '.keystore', '.sql', '.zip', '.apk'}:
        return False
    if name.startswith(('routes/', 'security/', 'utils/')):
        return path.suffix == '.py'
    if name.startswith('templates/'):
        return path.suffix == '.html'
    return name.startswith('static/') and not name.startswith('static/uploads/')


def git(*args):
    return subprocess.run(['git', *args], cwd=ROOT, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout


def build_bundle(revision, output):
    if not re.fullmatch(r'[0-9a-f]{40}', revision):
        raise ValueError('Use a pinned full commit SHA, not a mutable branch or working tree.')
    if git('rev-parse', '--verify', revision + '^{commit}').decode().strip() != revision:
        raise ValueError('Commit does not exist.')
    names = [name for name in git('ls-tree', '-r', '--name-only', revision).decode().splitlines() if allowed_path(name)]
    if not (ROOT_FILES | DB_FILES).issubset(names):
        raise ValueError('The committed release is missing required runtime/migration files.')
    hashes = {}
    with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_DEFLATED) as bundle:
        for name in sorted(names):
            content = git('show', f'{revision}:{name}')
            hashes[name] = hashlib.sha256(content).hexdigest()
            bundle.writestr(name, content)
        manifest = {'source_sha': revision, 'files_sha256': hashes, 'format': 1}
        bundle.writestr('schoolsync-release.json', json.dumps(manifest, sort_keys=True, indent=2))
    return {'source_sha': revision, 'files': len(names), 'archive_sha256': hashlib.sha256(Path(output).read_bytes()).hexdigest()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--revision', required=True)
    parser.add_argument('--output', required=True)
    args = parser.parse_args()
    output = Path(args.output)
    if not output.parent.is_dir() or output.exists():
        parser.error('Output needs an existing parent and a new, nonexisting artifact path.')
    print(json.dumps(build_bundle(args.revision, output), sort_keys=True))


if __name__ == '__main__':
    main()
