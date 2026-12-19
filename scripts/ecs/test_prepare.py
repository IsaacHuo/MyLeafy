import hashlib
import io
import json
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest.mock import patch

import prepare

COMMIT = 'a' * 40
SITE = 'b' * 40
RUN = dict(path='.github/workflows/ci.yml', event='workflow_dispatch', head_branch='main',
           conclusion='success', head_repository={'full_name':prepare.BACKEND}, head_sha=COMMIT)


class HandoffTests(unittest.TestCase):
    def test_run_gate(self):
        self.assertEqual(prepare.checked_run(RUN), COMMIT)
        for field, value in [('path','other.yml'),('event','push'),('head_branch','feature'),
                             ('conclusion','cancelled'),('head_repository',{'full_name':'other/repo'}),
                             ('head_sha','partial')]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                prepare.checked_run({**RUN,field:value})

    def test_identity_digest_and_contents(self):
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'release.tar.gz'
            def create(body):
                files={key:hashlib.sha256(b'good').hexdigest() for key in ['backend/dist/server.mjs','site/dist/index.html']}
                manifest=json.dumps(dict(version=1, commit=COMMIT, siteCommit=SITE, files=files)).encode()
                with tarfile.open(path,'w:gz') as package:
                    for name, data in [('release-manifest.json',manifest), *[(n,body) for n in files]]:
                        entry=tarfile.TarInfo('./'+name)
                        entry.size=len(data)
                        package.addfile(entry,io.BytesIO(data))
                digest=hashlib.sha256(path.read_bytes()).hexdigest()
                Path(str(path)+'.sha256').write_text(digest)
                return digest
            digest=create(b'good')
            self.assertEqual(prepare.validate(path,COMMIT),(SITE,digest))
            with self.assertRaisesRegex(ValueError,'revisions'):
                prepare.validate(path,SITE)
            path.write_bytes(b'bad')
            with self.assertRaisesRegex(ValueError,'digest'):
                prepare.validate(path,COMMIT)
            create(b'bad')
            with self.assertRaisesRegex(ValueError,'contents'):
                prepare.validate(path,COMMIT)

    @patch('prepare.validate',return_value=(SITE,'c'*64))
    @patch('prepare.subprocess.run')
    @patch('prepare.subprocess.check_output',return_value=json.dumps(RUN))
    @patch('prepare.workbench')
    def test_only_explicit_stage_can_transfer(self,wb,output,run,validate):
        prepare.prepare(42,False)
        wb.assert_not_called()
        self.assertEqual(run.call_count,1)
        prepare.prepare(42,True)
        self.assertEqual(wb.call_count,2)
        self.assertIn('environment=staging',run.call_args.args[0])
        self.assertNotIn('environment=production',run.call_args.args[0])
