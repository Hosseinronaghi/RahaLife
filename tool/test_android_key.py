"""Use only disposable test fixtures. No APK is built or signed here."""
from pathlib import Path
import hashlib
import os
import secrets
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from check_android_key import check_key


class SigningGuardTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.store = Path(directory.name) / 'fixture.p12'
        self.password = secrets.token_hex(16)
        environment = patch.dict(os.environ, RAHA_ANDROID_KEYSTORE_PASSWORD=self.password)
        environment.start()
        self.addCleanup(environment.stop)
        self.args = ['keytool', '-keystore', str(self.store), '-alias', 'fixture',
                     '-storepass:env', 'RAHA_ANDROID_KEYSTORE_PASSWORD']
        subprocess.run(self.args + ['-genkeypair', '-keyalg', 'EC',
                       '-dname', 'CN=Temporary unit test', '-validity', '1'],
                       check=True, capture_output=True)
        self.der = subprocess.check_output(self.args + ['-exportcert'])
        self.digest = hashlib.sha256(self.der).hexdigest()

    def test_match_and_mismatch(self):
        check_key(self.store, 'fixture', self.digest, ci=True)
        with self.assertRaisesRegex(SystemExit, 'mismatch'):
            check_key(self.store, 'fixture', '00' * 32, ci=True)
        with self.assertRaises(SystemExit):
            check_key(self.store, 'missing', self.digest, ci=True)
        with patch.dict(os.environ, RAHA_ANDROID_KEYSTORE_PASSWORD='wrong-pass'):
            with self.assertRaises(SystemExit):
                check_key(self.store, 'fixture', self.digest, ci=True)

    def test_certificate_alone_is_insufficient(self):
        self.store.unlink()
        subprocess.run(self.args + ['-importcert', '-noprompt'], input=self.der,
                       check=True, capture_output=True)
        with self.assertRaisesRegex(SystemExit, 'private key'):
            check_key(self.store, 'fixture', self.digest, ci=True)


class LocalSetupTest(unittest.TestCase):
    def test_existing_settings_block_setup(self):
        from setup_android_signing import inventory, PIN, STORE
        for responses in ([PIN], ['', STORE]):
            with patch('subprocess.check_output', side_effect=responses):
                with self.assertRaises(SystemExit):
                    inventory()

    def test_verified_copies_are_never_overwritten(self):
        from setup_android_signing import prepare
        with tempfile.TemporaryDirectory() as tmp, patch.dict(os.environ):
            first = Path(tmp) / 'one.p12'
            second = Path(tmp) / 'two.p12'
            password = secrets.token_hex(20)
            pin = prepare(first, second, password)
            self.assertEqual(len(pin), 64)
            saved = first.read_bytes()
            self.assertEqual(saved, second.read_bytes())
            with self.assertRaises(SystemExit):
                prepare(first, second, password)
            self.assertEqual(first.read_bytes(), saved)
