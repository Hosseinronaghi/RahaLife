"""One-time, local Raha Life key setup. Never run on a CI worker."""
import argparse
import base64
import getpass
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile

from check_android_key import check_key

REPO = 'Hosseinronaghi/RahaLife'
PIN = 'RAHA_ANDROID_RELEASE_CERT_SHA256'
ALIAS = 'rahalife'
STORE = 'RAHA_ANDROID_KEYSTORE_PASSWORD'
KEYS = ('RAHA_ANDROID_KEYSTORE_BASE64', STORE,
        'RAHA_ANDROID_KEY_ALIAS', 'RAHA_ANDROID_KEY_PASSWORD')


def inventory():
    def names(kind):
        result = subprocess.check_output([
            'gh', 'api', '--hostname', 'github.com', '--paginate',
            f'repos/{REPO}/actions/{kind}', '--jq', f'.{kind}[].name'
        ], text=True)
        return set(result.splitlines())
    if PIN in names('variables') or names('secrets').intersection(KEYS):
        raise SystemExit('Signing configuration already exists. Never replace it.')


def exclusive(path, data):
    with path.open('xb') as f:
        f.write(data)
        f.flush()
        os.fsync(f.fileno())


def prepare(primary, backup, password):
    if primary == backup or primary.exists() or backup.exists():
        raise SystemExit('Use two separate, unused file paths.')
    if not re.fullmatch(r'[A-Za-z0-9_-]{24,128}', password):
        raise SystemExit('Use a password manager to create 24-128 random letters, digits, _ or -.')
    os.environ[STORE] = password
    args = ['keytool', '-alias', ALIAS, '-storetype', 'PKCS12', '-storepass:env', STORE]
    with tempfile.TemporaryDirectory(dir=primary.parent) as temp:
        path = Path(temp) / 'new.p12'
        subprocess.run(args + ['-keystore', str(path), '-genkeypair', '-keyalg',
                        'RSA', '-keysize', '3072', '-validity', '15000',
                        '-dname', 'CN=Raha Life Android Release'], check=True)
        data = path.read_bytes()
        digest = hashlib.sha256(subprocess.check_output(
            args + ['-keystore', str(path), '-exportcert'])).hexdigest()
        exclusive(primary, data)
        exclusive(backup, data)
    for path in (primary, backup):
        if path.read_bytes() != data:
            raise SystemExit('Backup verification failed. Keep the original file.')
        check_key(path, ALIAS, digest, ci=True)
    return digest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('primary', type=Path)
    parser.add_argument('backup', type=Path)
    parser.add_argument('--configure-github', action='store_true',
                        help=f'Install signing credentials into {REPO} Actions secrets')
    args = parser.parse_args()
    if os.environ.get('CI') or os.environ.get('GITHUB_ACTIONS'):
        parser.error('Use a trusted local workstation.')
    os.umask(0o077)
    primary, backup = args.primary.resolve(), args.backup.resolve()
    for path in (primary, backup):
        if not path.parent.is_dir() or any((d / '.git').exists() for d in path.parents):
            parser.error('Choose existing private directories outside Git.')
    if primary.parent == backup.parent:
        parser.error('Use a separate backup location.')
    if args.configure_github:
        inventory()
    password = getpass.getpass('New password saved in your password manager: ')
    if password != getpass.getpass('Repeat password: '):
        parser.error('Passwords differ.')
    digest = prepare(primary, backup, password)
    print('Both copies verified. Keep both. Certificate SHA-256:', digest)
    if args.configure_github:
        inventory()
        os.environ.pop(STORE, None)
        values = [base64.b64encode(primary.read_bytes()), password.encode(),
                  ALIAS.encode(), password.encode()]
        target = ['--repo', 'github.com/' + REPO]
        for name, value in zip(KEYS, values):
            subprocess.run(['gh', 'secret', 'set', name, *target], input=value, check=True)
        subprocess.run(['gh', 'variable', 'set', PIN, '--body', digest, *target], check=True)
        print('Signing configured for', REPO)


if __name__ == '__main__':
    main()
