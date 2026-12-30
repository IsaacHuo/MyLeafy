import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import activate


class ActivationTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        patcher = patch.object(activate, 'CONFIG', self.root)
        patcher.start()
        self.addCleanup(patcher.stop)
        deploy = self.root / 'backend/deploy'
        deploy.mkdir(parents=True)
        self.public = self.root / 'Caddyfile'
        blocks = ''.join(f'{name} {{\n  handle {{\n    old\n  }}\n}}\n'
                         for group in activate.SITES.values() for name in group)
        self.original = 'import local-settings\n' + blocks + 'import other-site\n'
        self.public.write_text(self.original)
        (deploy / 'Caddyfile.public').write_text(blocks.replace('old', 'new'))
        for name in ('Caddyfile.private', 'Caddyfile.monitoring-routes'):
            (self.root / name).write_text('old')
            (deploy / name).write_text('new')
        self.manifest = {'commit': 'a' * 40, 'files': {}}

    def apply(self, target='staging'):
        return activate.activate(target, self.root, self.manifest)

    @patch('activate.verify')
    @patch('activate.reload_caddy')
    def test_isolation_preserves_imports_and_skips_repeated_reload(self, reload, verify):
        self.assertEqual(self.apply(), ['Caddyfile', 'Caddyfile.private'])
        staged = self.public.read_text()
        self.assertEqual(staged.count('new'), 2)
        self.assertIn('\nmyleafy.space {\n  handle {\n    old', staged)
        self.assertEqual((self.root / 'Caddyfile.monitoring-routes').read_text(), 'old')
        self.assertEqual(self.apply(), [])
        self.assertEqual(reload.call_count, 1)
        self.assertEqual(verify.call_count, 2)
        (self.root / 'Caddyfile.private').write_text('staging-only')
        self.assertEqual(self.apply('production'), ['Caddyfile', 'Caddyfile.monitoring-routes'])
        self.assertEqual((self.root / 'Caddyfile.private').read_text(), 'staging-only')
        self.assertEqual(self.public.read_text(), self.original.replace('old', 'new'))

    def test_no_silent_missing_or_duplicate_site(self):
        for broken in ('', self.original * 2):
            with self.assertRaises(ValueError):
                activate.routes(self.original, broken, 'production')

    def test_validation_and_live_failures_restore_both_files(self):
        for failed in ('reload', 'verify'):
            with patch('activate.reload_caddy') as reload, patch('activate.verify') as verify:
                if failed == 'reload':
                    reload.side_effect = [RuntimeError(), None]
                else:
                    verify.side_effect = RuntimeError()
                with self.assertRaises(RuntimeError):
                    self.apply()
                self.assertEqual(reload.call_count, 2)
                self.assertEqual(self.public.read_text(), self.original)
                self.assertEqual((self.root / 'Caddyfile.private').read_text(), 'old')

    def test_reject_wrong_environment_spa_fallback_and_admin_access(self):
        commit = self.manifest['commit']
        good = json.dumps(dict(commit=commit, environment='production', status='ok')).encode()
        files = {'site/dist/' + name: hashlib.sha256(name.encode()).hexdigest()
                 for name in ('index.html', 'campus/calendar/index.html', 'campus/calendar.jpg',
                              'campus/timetable/index.html', 'campus/timetable.jpg')}
        responses = [good, good, b'index.html', b'index.html', b'campus/calendar/index.html',
                     b'campus/calendar.jpg', b'campus/timetable/index.html', b'campus/timetable.jpg', b'401']
        with patch('activate.fetch', side_effect=responses):
            activate.verify('production', commit, files)
        for i, wrong in [(0, b'{}'), (1, b'{}'), (4, b'index.html'), (7, b''), (8, b'200')]:
            invalid = responses.copy()
            invalid[i] = wrong
            with patch('activate.fetch', side_effect=invalid), self.assertRaises(ValueError):
                activate.verify('production', commit, files)
