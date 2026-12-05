import unittest

from verify_android_upgrade import certificate_fingerprints


class CertificateFingerprintsTest(unittest.TestCase):
    def test_scheme_prefixed_sdk_output(self):
        digest = '132c129a09affff32ed5241e944e410a5cd6ffc8626cdc2c84e1dda2876ebdb3'
        output = (
            'V2 Signer: certificate DN: C=US, O=Android, CN=Android Debug\n'
            f'V2 Signer: certificate SHA-256 digest: {digest}\n'
            f'Source Stamp Signer certificate SHA-256 digest: {"ab" * 32}\n'
        )
        self.assertEqual(certificate_fingerprints(output), {digest})

    def test_numbered_and_sdk_scoped_signers(self):
        digest = 'ab' * 32
        colon_digest = ':'.join(['AB'] * 32)
        output = (
            f'Signer #1 certificate SHA-256 digest: {digest}\n'
            f'Signer (minSdkVersion=28, maxSdkVersion=32) certificate SHA-256 digest: {colon_digest}\n'
        )
        self.assertEqual(certificate_fingerprints(output), {digest})
