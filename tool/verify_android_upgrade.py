#!/usr/bin/env python3
"""Verify Android package identity, increasing version code and signing certificate."""
import argparse
from pathlib import Path
import re
import subprocess

HEX = r'(?:[0-9a-f]{64}|(?:[0-9a-f]{2}:){31}[0-9a-f]{2})'
CERTIFICATE = re.compile(
    # Newer SDK tools may label the scheme explicitly, e.g. V2 Signer:.
    rf'^\s*(?:V[1-4](?:\.[0-9]+)?\s+)?Signer(?:\s+#\d+|\s+\(minSdkVersion=[^\r\n]*\))?'
    rf':?\s+certificate\s+SHA-256\s+digest\s*:\s*(?P<digest>{HEX})\s*$',
    re.IGNORECASE,
)


def certificate_fingerprints(output):
    # Match verified APK signers only, excluding source stamps and public keys.
    return {
        match['digest'].replace(':', '').lower()
        for line in output.splitlines()
        if (match := CERTIFICATE.fullmatch(line))
    }


def certificate(path):
    result = subprocess.run(
        ['apksigner', 'verify', '--print-certs', str(path)],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        check=False,
    )
    if result.returncode:
        raise SystemExit(f'APK signature verification failed for {path}: {result.stderr.strip()}')
    values = certificate_fingerprints(result.stdout)
    if not values:
        raise SystemExit(f'Could not read a verified APK signer for {path}:\n{result.stdout}')
    return values


def bundle_certificate(path):
    locale = ['-J-Duser.language=en', '-J-Duser.country=US']
    verified = subprocess.check_output(
        ['jarsigner', *locale, '-verify', str(path)],
        text=True, stderr=subprocess.STDOUT,
    )
    if 'jar verified.' not in verified or 'unsigned entries' in verified.lower():
        raise SystemExit(f'Bundle is not completely signed: {path}')
    output = subprocess.check_output(
        ['keytool', *locale, '-printcert', '-jarfile', str(path)],
        text=True, stderr=subprocess.STDOUT,
    )
    # Only leaf certificates are signing identities, not their issuers.
    fingerprints = set()
    leaf = False
    for line in output.splitlines():
        if match := re.fullmatch(r'Certificate #(\d+):', line.strip()):
            leaf = match[1] == '1'
        elif leaf and (match := re.fullmatch(rf'SHA256:\s*({HEX})', line.strip(), re.I)):
            fingerprints.add(match[1].replace(':', '').lower())
            leaf = False
    return fingerprints


def manifest(field, path):
    return subprocess.check_output(
        ['apkanalyzer', 'manifest', field, str(path)], text=True,
    ).strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--expect-cert', metavar='SHA256', help='check APKs or AABs against a pinned certificate')
    parser.add_argument('apks', metavar='APK', type=Path, nargs='+')
    args = parser.parse_args()
    for path in args.apks:
        if not path.is_file():
            parser.error(f'missing APK: {path}')
    if args.expect_cert is not None:
        if not re.fullmatch(HEX, args.expect_cert, re.IGNORECASE):
            parser.error('expected a SHA-256 certificate fingerprint')
        expected = args.expect_cert.replace(':', '').lower()
        for path in args.apks:
            read_signer = bundle_certificate if path.suffix.lower() == '.aab' else certificate
            if read_signer(path) != {expected}:
                raise SystemExit(f'Signing certificate differs from the pinned release certificate: {path}')
        print('PASS: all Android packages are signed by the pinned release certificate.')
        return

    if len(args.apks) != 2:
        parser.error('provide the previous APK and the new APK')
    old, new = args.apks
    if manifest('application-id', old) != manifest('application-id', new):
        raise SystemExit('Application ID changed')
    old_code = int(manifest('version-code', old))
    new_code = int(manifest('version-code', new))
    if new_code <= old_code:
        raise SystemExit(f'versionCode must increase: {old_code} → {new_code}')
    old_certs, new_certs = certificate(old), certificate(new)
    if len(old_certs) != 1 or old_certs != new_certs:
        raise SystemExit('Expected both APKs to use the same single signing certificate')
    print(f'PASS: package ID, increasing versionCode ({old_code} → {new_code}) and matching signer.')


if __name__ == '__main__':
    main()
