"""Apply only the released environment's Caddy routes and verify the live site."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

CONFIG = Path('/etc/myleafy')
SITES = {
    'staging': ('staging.myleafy.space', 'api-staging.myleafy.space, downloads-staging.myleafy.space'),
    'production': ('myleafy.space', 'api.myleafy.space, downloads.myleafy.space', 'www.myleafy.space'),
}


def routes(current, source, target):
    # Only top-level blocks have unindented closing braces. Keep host imports and probe addresses.
    for name in SITES[target]:
        pattern = re.compile(r'^' + re.escape(name) + r' \{\n.*?^\}$', re.M | re.S)
        blocks = pattern.findall(source)
        if len(blocks) != 1 or len(pattern.findall(current)) != 1:
            raise ValueError('Unexpected Caddy block: ' + name)
        current = pattern.sub(lambda _: blocks[0], current)
    return current


def fetch(url, *args):
    return subprocess.check_output(['curl', '-sS', '--max-time', '25', '--retry', '2', *args, url])


def verify(target, commit, files):
    base = 'https://' + SITES[target][0]
    api = 'https://' + SITES[target][1].split(',')[0]
    for url in (api + '/health', base + '/release.json'):
        info = json.loads(fetch(url, '-f'))
        if (info.get('environment') != target or info.get('commit') != commit
                or (url.endswith('/health') and info.get('status') != 'ok')):
            raise ValueError('Wrong release or health: ' + url)
    pages = {'/': 'index.html', '/admin/users': 'index.html'}
    for page in ('calendar', 'timetable'):
        pages[f'/campus/{page}/'] = f'campus/{page}/index.html'
        pages[f'/campus/{page}.jpg'] = f'campus/{page}.jpg'
    for path, asset in pages.items():
        if hashlib.sha256(fetch(base + path, '-f')).hexdigest() != files['site/dist/' + asset]:
            raise ValueError('Unexpected public content: ' + path)
    status = fetch(base + '/api/admin/me', '-o', '/dev/null', '-w', '%{http_code}',
                   '-H', 'Origin: ' + base, '-H', 'Sec-Fetch-Site: same-origin',
                   '-H', 'X-Leafy-Admin-CSRF: 1')
    if status != b'401':
        raise ValueError('Unexpected anonymous admin response')


def reload_caddy():
    subprocess.run(['/usr/local/bin/caddy', 'validate', '--config', str(CONFIG / 'Caddyfile'),
                    '--adapter', 'caddyfile'], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(['systemctl', 'reload', 'myleafy-caddy'], check=True)


def activate(target, release, manifest):
    deploy = release / 'backend/deploy'
    public = CONFIG / 'Caddyfile'
    candidates = {public: routes(public.read_text(), (deploy / 'Caddyfile.public').read_text(), target)}
    extra = 'Caddyfile.private' if target == 'staging' else 'Caddyfile.monitoring-routes'
    candidates[CONFIG / extra] = (deploy / extra).read_text()
    changed = {p: text for p, text in candidates.items() if p.read_text() != text}
    if changed:
        backup = Path(tempfile.mkdtemp(prefix='before-' + target + '-', dir=CONFIG))
        for p, text in changed.items():
            shutil.copy2(p, backup / p.name)
            tmp = backup / (p.name + '.new')
            tmp.write_text(text)
            tmp.chmod(0o644)
    try:
        if changed:
            for p in changed:
                os.replace(backup / (p.name + '.new'), p)
            reload_caddy()
        verify(target, manifest['commit'], manifest['files'])
    except Exception:
        if changed:
            for p in changed:
                shutil.copy2(backup / p.name, p)
            reload_caddy()
            print('Restored previous Caddy configuration', file=sys.stderr)
        raise
    return [p.name for p in changed]


def main(target, commit, site):
    if target not in SITES or not all(re.fullmatch('[0-9a-f]{40}', v) for v in (commit, site)):
        raise ValueError('Invalid release')
    with open('/run/lock/myleafy-caddy.lock', 'w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        root = Path('/opt/myleafy') / target
        release = (root / 'current').resolve(strict=True)
        manifest = json.loads((release / 'release-manifest.json').read_text())
        if release != root / 'releases' / commit or manifest['commit'] != commit or manifest['siteCommit'] != site:
            raise ValueError('Installed release mismatch')
        for suffix in ('public', 'private' if target == 'staging' else 'monitoring-routes'):
            key = 'backend/deploy/Caddyfile.' + suffix
            if hashlib.sha256((release / key).read_bytes()).hexdigest() != manifest['files'][key]:
                raise ValueError('Caddy source checksum mismatch')
        changed = activate(target, release, manifest)
        print(json.dumps({'changed': changed, 'publicChecks': True}))


if __name__ == '__main__':
    main(*sys.argv[1:])
