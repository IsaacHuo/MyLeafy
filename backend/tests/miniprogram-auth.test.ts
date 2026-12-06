import { afterEach, expect, it, vi } from 'vitest';
import { TestDatabase } from './sqlite-local';
import { auth, type BackendEnv } from '../src/auth';
import { adminHydrate } from '../src/admin-data';
import type { AdminContext } from '../src/admin-auth';
import { app } from '../src/index';
import { ChangeSignals } from '../src/signals';
import type { ObjectStore } from '../src/runtime/types';
import { bootstrap } from '../src/identity';

const fixtures: { db: TestDatabase; signals: ChangeSignals }[] = [];
afterEach(() => {
  vi.unstubAllGlobals();
  for (const { db, signals } of fixtures.splice(0)) {
    signals.close();
    db.close();
  }
});

function setup() {
  const db = new TestDatabase();
  db.sqlite.exec("UPDATE backend_control SET mode='active'");
  const signals = new ChangeSignals({ DB: db });
  fixtures.push({ db, signals });
  const unusedFiles: ObjectStore = {
    async put() { throw new Error('Unexpected file write'); },
    async get() { throw new Error('Unexpected file read'); },
    async head() { throw new Error('Unexpected file metadata read'); },
    async delete() { throw new Error('Unexpected file deletion'); },
  };
  const env: BackendEnv = {
    DB: db, SIGNALS: signals, ENVIRONMENT: 'staging', API_ORIGIN: 'https://api.test.invalid',
    SITE_ORIGIN: 'https://site.test.invalid', AUTH_SECRET: 'test-secret-with-more-than-32-characters',
    WECHAT_MINIPROGRAM_APP_ID: 'wxaaaaaaaaaaaaaaaa', WECHAT_MINIPROGRAM_APP_SECRET: 'synthetic-only',
    FILES: unusedFiles, RELEASES: unusedFiles,
  };
  const codes = new Set<string>();
  const upstream = vi.fn(async (url: URL) => {
    expect(url.origin + url.pathname).toBe('https://api.weixin.qq.com/sns/jscode2session');
    expect(url.searchParams.get('appid')).toBe(env.WECHAT_MINIPROGRAM_APP_ID);
    const code = url.searchParams.get('js_code')!;
    if (codes.has(code)) return Response.json({ errcode: 40163 });
    codes.add(code);
    return Response.json({ openid: code.split('-')[0], session_key: 'fixture-session-key' });
  });
  vi.stubGlobal('fetch', upstream);
  let address = 0;
  const call = (path: string, method: string, body?: object, token?: string) =>
    app.fetch(new Request(env.API_ORIGIN + '/v1/miniprogram/auth/' + path, {
      method,
      headers: {
        'X-Leafy-Client-IP': '192.0.2.' + ++address,
        ...(body ? { 'Content-Type': 'application/json' } : {}),
        ...(token ? { Authorization: 'Bearer ' + token } : {}),
      },
      ...(body ? { body: JSON.stringify(body) } : {}),
    }), env);
  return { db, env, upstream, call };
}

it('registers once, uses the shared admin profile, isolates the signed session and revokes it', async () => {
  const { call, db, env } = setup();
  const unregistered = await call('sign-in', 'POST', { action: 'resume', code: 'openid-first' });
  expect(unregistered.status).toBe(200);
  expect(await unregistered.json()).toEqual({ state: 'unregistered' });
  expect(db.sqlite.prepare('SELECT count(*) n FROM identity_user').get()?.n).toBe(0);
  expect(db.sqlite.prepare("SELECT 1 FROM campuses WHERE id='general'").get()).toBeUndefined();

  const registered = await call('sign-in', 'POST', { action: 'register', code: 'openid-second' });
  expect(registered.status).toBe(200);
  expect(registered.headers.get('set-auth-token')).toBeTruthy();
  const token = registered.headers.get('set-auth-token')!;
  const identity = await registered.json() as { state: string; userId: string };
  expect(identity).toEqual({ state: 'ready', userId: expect.any(String) });
  const rows = db.sqlite.prepare('SELECT * FROM profiles').all();
  expect(rows).toHaveLength(1);
  expect(db.sqlite.prepare("SELECT status,is_community_enabled,is_system FROM campuses WHERE id='general'").get())
    .toMatchObject({ status: 'disabled', is_community_enabled: 0, is_system: 1 });
  const [profile] = await adminHydrate(env, { role: 'super_admin' } as AdminContext, 'profiles', rows);
  expect(profile).toMatchObject({ campus_id: 'general', community_access_status: 'general', wechat_linked: true });

  const legacySession = await auth(env).api.getSession({ headers: new Headers({ Authorization: 'Bearer ' + token }) });
  expect(legacySession).toBeNull();
  const session = await call('session', 'GET', undefined, token);
  expect(await session.json()).toEqual(identity);
  const replay = await call('sign-in', 'POST', { action: 'resume', code: 'openid-second' });
  expect(replay.status).toBe(401);
  expect(await replay.json()).toMatchObject({ code: 'invalid_wechat_code' });

  const resumed = await call('sign-in', 'POST', { action: 'resume', code: 'openid-third' });
  expect(await resumed.json()).toEqual(identity);
  const nextToken = resumed.headers.get('set-auth-token')!;
  expect((await call('sign-out', 'POST', {}, token)).status).toBe(200);
  expect((await call('session', 'GET', undefined, token)).status).toBe(401);
  expect((await call('account', 'DELETE', { code: 'wrong-fourth' }, nextToken)).status).toBe(403);
  expect((await call('account', 'DELETE', { code: 'openid-fifth' }, nextToken)).status).toBe(200);
  expect(db.sqlite.prepare('SELECT count(*) n FROM profiles').get()?.n).toBe(0);
  expect(db.sqlite.prepare('SELECT count(*) n FROM identity_account').get()?.n).toBe(0);
  expect((await call('session', 'GET', undefined, nextToken)).status).toBe(401);
});

it('links only an authenticated, verified shared identity and keeps it unchanged on conflict', async () => {
  const { call, db, env } = setup();
  async function verifiedUser(email: string) {
    const signIn = await auth(env).handler(new Request(env.API_ORIGIN + '/v1/auth/sign-in/anonymous', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: '{}',
    }));
    expect(signIn.status).toBe(200);
    const { user } = await signIn.json() as { user: { id: string } };
    db.sqlite.prepare('UPDATE identity_user SET email=?, emailVerified=1, isAnonymous=0 WHERE id=?').run(email,user.id);
    return { user, token: signIn.headers.get('set-auth-token')! };
  }
  const first = await verifiedUser('first@example.invalid');
  const second = await verifiedUser('second@example.invalid');
  const existing = await bootstrap(env, new Request(env.API_ORIGIN + '/v1/profile/bootstrap', {
    method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + first.token },
    body: JSON.stringify({ campus_id: 'general', edu_id: first.user.id }),
  }));
  expect((await call('sign-in', 'POST', { action: 'link', code: 'shared-one' })).status).toBe(401);
  const linked = await call('sign-in', 'POST', { action: 'link', code: 'shared-one' }, first.token);
  expect(await linked.json()).toEqual({ state: 'ready', userId: first.user.id });
  expect((await call('session', 'GET', undefined, first.token)).status).toBe(401);
  expect((await call('sign-in', 'POST', { action: 'link', code: 'shared-two' }, second.token)).status).toBe(409);
  expect((await call('sign-in', 'POST', { action: 'link', code: 'other-first' }, first.token)).status).toBe(409);
  expect(db.sqlite.prepare("SELECT count(*) n FROM identity_account WHERE providerId='wechat-miniprogram'").get()?.n).toBe(1);
  expect(db.sqlite.prepare('SELECT id FROM profiles').all()).toEqual([{ id: existing.profile.id }]);
});

it('leaves production and unconfigured staging disabled before exchanging a code', async () => {
  const { env, upstream, call } = setup();
  env.ENVIRONMENT = 'production';
  expect((await call('sign-in', 'POST', { action: 'register', code: 'any-one' })).status).toBe(503);
  env.ENVIRONMENT = 'staging';
  delete env.WECHAT_MINIPROGRAM_APP_SECRET;
  expect((await call('sign-in', 'POST', { action: 'register', code: 'any-two' })).status).toBe(503);
  expect(upstream).not.toHaveBeenCalled();
});

it('requires the mini session and staging configuration before calling the BJFU portal', async () => {
  const { call, env, upstream } = setup();
  const registered = await call('sign-in', 'POST', { action: 'register', code: 'student-first' });
  const token = registered.headers.get('set-auth-token')!;
  const challenge = (session?: string) => app.fetch(new Request(env.API_ORIGIN + '/v1/miniprogram/school/bjfu/challenge', {
    method: 'POST',
    headers: session ? { Authorization: 'Bearer ' + session } : {},
  }), env);
  expect((await challenge()).status).toBe(401);
  expect((await challenge(token)).status).toBe(503);
  expect(upstream).toHaveBeenCalledTimes(1);

  env.BJFU_TEACHING_TRANSPORT = 'https';
  const school = vi.fn()
    .mockResolvedValueOnce(new Response('abcdef#123', { headers: { 'Set-Cookie': 'JSESSIONID=fixture; HttpOnly' } }))
    .mockResolvedValueOnce(new Response(new Uint8Array([0xff, 0xd8, 0xff, 0xdb])));
  vi.stubGlobal('fetch', school);
  const reply = await challenge(token);
  expect(reply.status).toBe(200);
  expect(reply.headers.get('cache-control')).toBe('no-store');
  expect(await reply.json()).toEqual({ challengeId: expect.any(String), expiresAt: expect.any(Number), mime: 'image/jpeg', image: '/9j/2w==' });
  expect(school.mock.calls[0][0]).toBe('https://newjwxt.bjfu.edu.cn/Logon.do?method=logon&flag=sess');
  env.ENVIRONMENT = 'production';
  expect((await challenge(token)).status).toBe(503);
  expect(school).toHaveBeenCalledTimes(2);
});

it('restricts campus HTTP to the configured test account and its loopback gateway', async () => {
  const { call, env } = setup();
  const result = await call('sign-in', 'POST', { action: 'register', code: 'student-first' });
  const token = result.headers.get('set-auth-token')!;
  const { userId } = await result.json() as { userId: string };
  const challenge = () => app.fetch(new Request(env.API_ORIGIN + '/v1/miniprogram/school/bjfu/challenge', {
    method: 'POST', headers: { Authorization: 'Bearer ' + token },
  }), env);
  env.BJFU_TEACHING_TRANSPORT = 'campus-http';
  expect((await challenge()).status).toBe(503);
  env.BJFU_TEACHING_GATEWAY_PORT = '41863';
  env.BJFU_TEACHING_TEST_USER_ID = 'other-test-user';
  expect((await challenge()).status).toBe(403);
  env.BJFU_TEACHING_TEST_USER_ID = userId;
  const school = vi.fn()
    .mockResolvedValueOnce(new Response('abcdef#123', { headers: { 'Set-Cookie': 'JSESSIONID=fixture' } }))
    .mockResolvedValueOnce(new Response(new Uint8Array([0xff, 0xd8, 0xff, 0xdb])));
  vi.stubGlobal('fetch', school);
  expect((await challenge()).status).toBe(200);
  expect(school.mock.calls.map(args => args[0])).toEqual([
    'http://127.0.0.1:41863/Logon.do?method=logon&flag=sess',
    'http://127.0.0.1:41863/verifycode.servlet',
  ]);
});
