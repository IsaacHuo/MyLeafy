"""Validate a private Backend CI release and optionally hand it to the protected staging workflow."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tarfile
import tempfile

BACKEND = 'IsaacHuo/MyLeafy-Backend'
CLIENT = 'IsaacHuo/MyLeafy'
INSTANCE = ['-i', 'i-2ze251tg6q9u5s25jkq4', '-r', 'cn-beijing']


def checked_run(run):
    if (run['path'] != '.github/workflows/ci.yml' or run['event'] != 'workflow_dispatch'
            or run['head_branch'] != 'main' or run['conclusion'] != 'success'
            or run['head_repository']['full_name'] != BACKEND
            or not re.fullmatch('[0-9a-f]{40}', run['head_sha'])):
        raise ValueError('Expected a successful manual Backend CI run on main')
    return run['head_sha']


def validate(archive, commit):
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    if Path(str(archive) + '.sha256').read_text().strip() != digest:
        raise ValueError('Archive digest mismatch')
    with tarfile.open(archive) as package:
        manifest = json.load(package.extractfile('./release-manifest.json'))
        if (manifest['commit'] != commit or manifest['version'] != 1
                or not re.fullmatch('[0-9a-f]{40}', manifest['siteCommit'])):
            raise ValueError('Unexpected release revisions')
        files = {}
        for entry in package:
            if entry.isdir():
                continue
            if not entry.isfile() or not entry.name.startswith('./') or '..' in Path(entry.name).parts:
                raise ValueError('Unexpected archive member')
            name = entry.name[2:]
            if name in files:
                raise ValueError('Duplicate archive member')
            files[name] = hashlib.sha256(package.extractfile(entry).read()).hexdigest()
        del files['release-manifest.json']
        if files != manifest['files'] or not {'backend/dist/server.mjs', 'site/dist/index.html'} <= files.keys():
            raise ValueError('Invalid release contents')
    return manifest['siteCommit'], digest


def workbench(*args):
    subprocess.run([sys.executable, str(Path(__file__).with_name('workbench-safe.py')), *args], check=True)


def prepare(run_id, stage):
    run = json.loads(subprocess.check_output(['gh', 'api', f'repos/{BACKEND}/actions/runs/{run_id}']))
    commit = checked_run(run)
    with tempfile.TemporaryDirectory() as directory:
        subprocess.run(['gh', 'run', 'download', str(run_id), '-R', BACKEND,
                        '--name', 'ecs-' + commit, '--dir', directory], check=True)
        archive = Path(directory) / f'myleafy-{commit}.tar.gz'
        site, digest = validate(archive, commit)
        print(json.dumps(dict(commit=commit, site=site, sha256=digest)))
        if not stage:
            return
        root = '/var/tmp/myleafy-verified'
        remote = f'{root}/{digest}.tar.gz'
        workbench('exec', *INSTANCE, '-c', f'install -d -o root -g root -m 700 {root} && test ! -L {root}', '-o', 'json')
        workbench('upload', str(archive), remote, *INSTANCE)
        subprocess.run(['gh', 'workflow', 'run', 'ecs-deploy.yml', '-R', CLIENT, '--ref', 'main',
                        '-f', 'environment=staging', '-f', 'commit=' + commit,
                        '-f', 'site=' + site, '-f', 'sha256=' + digest], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('run_id', type=int)
    parser.add_argument('--stage', action='store_true', help='Upload and start staging after verification')
    args = parser.parse_args()
    prepare(args.run_id, args.stage)
