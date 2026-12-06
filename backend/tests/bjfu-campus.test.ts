import { readFileSync } from 'node:fs';
import { expect, it, vi } from 'vitest';
import { BjfuCampus, encodeBjfuLogin } from '../src/school/bjfu-campus';

const fixtures = new URL('../../contracts/jwxt/fixtures/', import.meta.url);
const fixture = (name: string) => readFileSync(new URL(name, fixtures), 'utf8');
const encoding = JSON.parse(fixture('login_encoding.json')) as {
  key: string; cases: { account: string; password: string; encoded: string }[];
};
const knownTerm = '2025-2026-2';
const sampleInput = { account: '22222222', password: 'sample-only', captcha: 'a7jf', semesterId: knownTerm };

it('uses the existing undergraduate login encoding for the shared fixtures', () => {
  for (const sample of encoding.cases) {
    expect(encodeBjfuLogin(encoding.key, sample.account, sample.password)).toBe(sample.encoded);
  }
  expect(() => encodeBjfuLogin('<html>', 'guest', 'fixture')).toThrow('登录验证信息无效');
});

function upstream(...responses: Response[]) {
  return vi.fn<typeof fetch>(async () => {
    const response = responses.shift();
    if (!response) throw new Error('Unexpected upstream call');
    return response;
  });
}

function challengeResponses() {
  const headers = new Headers();
  headers.append('Set-Cookie', 'JSESSIONID=first; Path=/; HttpOnly');
  headers.append('Set-Cookie', 'SERVERID=school; Path=/');
  headers.append('Set-Cookie', 'unrelated=never-forward; Path=/');
  return [
    new Response(encoding.key, { headers }),
    new Response(new Uint8Array([0xff, 0xd8, 0xff, 0xdb])),
  ] as const;
}

it('binds school cookies to a one-time mini session challenge and returns only the requested term', async () => {
  const request = upstream(...challengeResponses(), new Response(encoding.key),
    new Response(null, { status: 302, headers: { 'Location': '/jsxsd/xk/LoginToXk', 'Set-Cookie': 'JSESSIONID=next; HttpOnly' } }),
    new Response(null, { status: 302, headers: { 'Location': '/jsxsd/framework/xsMain.jsp', 'Set-Cookie': 'JSESSIONID=ready; HttpOnly' } }),
    new Response('学生个人中心'),
    new Response(fixture('timetable_semester_form.html') + fixture('timetable_kbcontent_div.html')));
  const campus = new BjfuCampus('campus-http', request);
  const challenge = await campus.challenge('mini-one');
  expect(challenge).toEqual({ challengeId: expect.any(String), expiresAt: expect.any(Number), mime: 'image/jpeg', image: '/9j/2w==' });
  expect(new Headers(request.mock.calls[1][1]?.headers).get('cookie')).toBe('JSESSIONID=first; SERVERID=school');

  const input = { ...sampleInput, challengeId: challenge.challengeId };
  await expect(campus.timetable('mini-two', input)).rejects.toMatchObject({ code: 'school_challenge_expired' });
  expect(request).toHaveBeenCalledTimes(2);
  const result = await campus.timetable('mini-one', input);
  expect(result).toMatchObject({ semesterId: knownTerm, result: 'records',
    courses: [{ id: expect.stringMatching(/^bjfu_[a-f0-9]{64}$/) }, { id: expect.any(String) }] });
  const [, loginReq] = request.mock.calls[3];
  expect(loginReq?.redirect).toBe('manual');
  expect((loginReq?.body as URLSearchParams).get('encoded')).toBe(encodeBjfuLogin(encoding.key, sampleInput.account, sampleInput.password));
  expect((loginReq?.body as URLSearchParams).get('RANDOMCODE')).toBe(sampleInput.captcha);
  expect(request.mock.calls[4][0]).toBe('http://newjwxt.bjfu.edu.cn/jsxsd/xk/LoginToXk');
  expect(request.mock.calls[4][1]).toMatchObject({ method: 'GET', body: undefined });
  expect(new Headers(request.mock.calls[4][1]?.headers).get('cookie')).toBe('JSESSIONID=next; SERVERID=school');
  expect(request.mock.calls[6][0]).toBe('http://newjwxt.bjfu.edu.cn/jsxsd/xskb/xskb_list.do?xnxq01id=' + knownTerm);
  expect(new Headers(request.mock.calls[6][1]?.headers).get('cookie')).toBe('JSESSIONID=ready; SERVERID=school');
  await expect(campus.timetable('mini-one', input)).rejects.toMatchObject({ code: 'school_challenge_expired' });
  expect(request).toHaveBeenCalledTimes(7);
});

it('keeps a wrong-term response and unauthenticated pages out of the successful sync path', async () => {
  for (const [page, code] of [
    [fixture('timetable_semester_form.html') + fixture('timetable_kbcontent_div.html'), 'school_timetable_unverified'],
    ['<html>请先登录</html>', 'school_session_invalid'],
  ]) {
    const request = upstream(...challengeResponses(), new Response(encoding.key), new Response('登录处理'), new Response(page));
    const campus = new BjfuCampus('https', request);
    const opened = await campus.challenge('mini-one');
    await expect(campus.timetable('mini-one', {
      ...sampleInput, semesterId: '2026-2027-1', challengeId: opened.challengeId,
    })).rejects.toMatchObject({ code });
    expect(String(request.mock.calls[0][0])).toMatch(/^https:\/\/newjwxt\.bjfu\.edu\.cn\//);
  }
});

it('rejects redirections outside the school and does not retry a failed captcha', async () => {
  const remote = upstream(...challengeResponses(), new Response(encoding.key),
    new Response(null, { status: 302, headers: { Location: 'https://elsewhere.invalid/collect' } }));
  const campus = new BjfuCampus('https', remote);
  let opened = await campus.challenge('mini-one');
  await expect(campus.timetable('mini-one', { ...sampleInput, challengeId: opened.challengeId }))
    .rejects.toMatchObject({ code: 'school_response_invalid' });
  expect(remote).toHaveBeenCalledTimes(4);

  const badCaptcha = upstream(...challengeResponses(), new Response(encoding.key), new Response('验证码错误'));
  const next = new BjfuCampus('https', badCaptcha);
  opened = await next.challenge('mini-one');
  await expect(next.timetable('mini-one', { ...sampleInput, challengeId: opened.challengeId }))
    .rejects.toMatchObject({ code: 'school_captcha_invalid' });
  expect(badCaptcha).toHaveBeenCalledTimes(4);
});
