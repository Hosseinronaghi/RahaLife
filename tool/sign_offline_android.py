"""Sign a locally held input only with the previous APK's signer. No installation."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile
from check_android_key import check_key
from verify_android_upgrade import certificate, manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('previous', 'unsigned', 'keystore', 'output'):
        parser.add_argument(name, type=Path)
    parser.add_argument('--alias', required=True)
    args = parser.parse_args()
    for path in (args.previous, args.unsigned, args.keystore):
        if not path.is_file():
            parser.error(f'Missing file: {path}')
    if args.output.exists():
        parser.error('Select a new output path.')
    for tool in ('apksigner', 'apkanalyzer', 'zipalign', 'keytool'):
        if not shutil.which(tool):
            parser.error(f'Missing Android SDK tool: {tool}')
    expected = certificate(args.previous)
    pin = Path(__file__).with_name('android_release_cert.sha256').read_text().strip()
    if expected != {pin}:
        parser.error('Previous APK is not from the permanent 4030 signing lineage.')
    for path in (args.previous, args.unsigned):
        if manifest('application-id', path) != 'com.raha.raha_life':
            parser.error('Unexpected package ID.')
    if len(expected) != 1:
        parser.error('Expected a single verified signer.')
    check_key(args.keystore, args.alias, next(iter(expected)))
    code = int(manifest('version-code', args.unsigned))
    if code <= int(manifest('version-code', args.previous)):
        parser.error('Version code must increase.')
    subprocess.run(['zipalign', '-c', '-P', '16', '4', str(args.unsigned)], check=True)
    with tempfile.TemporaryDirectory(dir=args.output.parent) as temp:
        signed = Path(temp) / 'candidate.apk'
        # apksigner prompts on the local terminal. Never accept passwords as flags.
        subprocess.run(['apksigner', 'sign', '--ks', str(args.keystore),
                        '--ks-key-alias', args.alias, '--out', str(signed),
                        str(args.unsigned)], check=True)
        if certificate(signed) != expected:
            parser.error('Different signing certificate. No APK exported.')
        with signed.open('rb') as src, args.output.open('xb') as dst:
            shutil.copyfileobj(src, dst)
    with args.output.open('rb') as src:
        print('Verified build', code, hashlib.file_digest(src, 'sha256').hexdigest())


if __name__ == '__main__':
    main()
