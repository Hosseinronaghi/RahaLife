"""Check an existing key against a trusted APK or digest. Never create a key."""
import argparse
import getpass
import os
from pathlib import Path
import re
import subprocess
from verify_android_upgrade import HEX, certificate, manifest


def check_key(store, alias, expected, *, ci=False):
    if not store.is_file() or not alias.strip():
        raise SystemExit('Existing keystore and alias required.')
    if not re.fullmatch(HEX, expected, re.I):
        raise SystemExit('Invalid SHA-256 pin.')
    base = ['keytool', '-J-Duser.language=en', '-J-Duser.country=US',
            '-keystore', str(store), '-alias', alias]
    base += ['-storepass:env', 'RAHA_ANDROID_KEYSTORE_PASSWORD']
    env = os.environ.copy()
    if not ci:
        env['RAHA_ANDROID_KEYSTORE_PASSWORD'] = getpass.getpass('Keystore password: ')
    if not env.get('RAHA_ANDROID_KEYSTORE_PASSWORD'):
        raise SystemExit('Keystore password required.')
    # keytool's verbose listing identifies the entry type as well as the
    # leaf certificate. Do not accept a public certificate without its key.
    result = subprocess.run(base + ['-list', '-v'], capture_output=True,
                            text=True, errors='replace', check=False, env=env)
    if result.returncode or 'Entry type: PrivateKeyEntry' not in result.stdout:
        raise SystemExit('Cannot unlock a private key for the specified alias.')
    match = re.search(rf'^\s*SHA256:\s*({HEX})\s*$', result.stdout, re.M | re.I)
    if not match or match[1].replace(':', '').lower() != expected.replace(':', '').lower():
        raise SystemExit('Signer mismatch. Keep the existing installation and original key.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('store', type=Path)
    parser.add_argument('--alias', required=True)
    choice = parser.add_mutually_exclusive_group(required=True)
    choice.add_argument('--previous', type=Path)
    choice.add_argument('--expect-cert')
    parser.add_argument('--ci', action='store_true')
    args = parser.parse_args()
    expected = args.expect_cert
    if args.previous:
        if manifest('application-id', args.previous) != 'com.raha.raha_life':
            parser.error('Reference APK is not Raha Life.')
        signers = certificate(args.previous)
        if len(signers) != 1:
            parser.error('Expected a single verified signer.')
        expected = next(iter(signers))
    check_key(args.store, args.alias, expected, ci=args.ci)
    print('PASS: private key entry matches the signing certificate.')


if __name__ == '__main__':
    main()
