import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('apple_distribution', Path(__file__).resolve().parents[2] / 'scripts/apple-distribution.py')
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

class NotarizationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='YerAc-notary-tests-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.artifact = self.root / 'Dist/test.zip'
        self.artifact.parent.mkdir()
        self.artifact.write_bytes(b'owned test artifact')
        self.calls = []
        self.status = 'Accepted'
        self.patchers = [patch.object(module, 'ROOT', self.root), patch.object(module, 'validate_app'), patch.object(module, 'authentication', return_value=[]), patch.object(module, 'run', side_effect=self.run_notary)]
        for p in self.patchers: p.start(); self.addCleanup(p.stop)
    def run_notary(self, args, timeout=90):
        action = args[2]; self.calls.append(action)
        if action == 'submit': return json.dumps({'id': '11111111-1111-1111-1111-111111111111'})
        if action == 'info': return json.dumps({'status': self.status})
        if action == 'log':
            Path(args[-1]).write_text(json.dumps({'issues': [] if self.status == 'Accepted' else [{'severity':'error'}]})); return ''
        raise AssertionError('Unexpected action')
    def test_accepted_receipt_is_reused_only_for_identical_bytes(self):
        module.notarize(self.artifact, 'app')
        module.notarize(self.artifact, 'app')
        self.assertEqual(self.calls.count('submit'), 1)
        self.artifact.write_bytes(b'changed owned test artifact')
        module.notarize(self.artifact, 'app')
        self.assertEqual(self.calls.count('submit'), 2)
    def test_rejection_fails_closed_and_keeps_diagnostic_log(self):
        self.status = 'Invalid'
        with self.assertRaises(RuntimeError): module.notarize(self.artifact, 'app')
        receipt = json.loads((self.root / 'Dist/notarization/app.json').read_text())
        self.assertEqual(receipt['status'], 'Invalid')
        self.assertTrue((self.root / 'Dist/notarization/app-log.json').is_file())
    def test_outside_distribution_directory_is_never_submitted(self):
        personal = self.root / 'personal.zip'; personal.write_bytes(b'owned fake personal file')
        with self.assertRaises(RuntimeError): module.notarize(personal, 'app')
        self.assertEqual(self.calls, [])
    def test_missing_developer_id_cannot_silently_use_ad_hoc(self):
        with patch.dict(module.os.environ, {'YERAC_SIGN_IDENTITY':'-', 'YERAC_EXPECTED_TEAM_ID':'AAAAAAAAAA'}):
            with self.assertRaises(RuntimeError): module.identity()

if __name__ == '__main__': unittest.main()
