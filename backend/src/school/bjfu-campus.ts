import { createHash, randomUUID } from 'node:crypto';
import { ApiError, readBytes } from '../http';
import { parseBjfuTimetable } from './bjfu-timetable';

const challengePath = '/Logon.do?method=logon&flag=sess';
const loginPath = '/Logon.do?method=logon';
const timetablePath = '/jsxsd/xskb/xskb_list.do';
const challengeLifetime = 2 * 60_000;
const upstreamTimeout = 5_000;
const maxChallenges = 64;

type Cookies = Map<string, string>;
type PendingChallenge = { id: string; expiresAt: number; issuedAt: number; ready: boolean; cookies: Cookies };

function keyParts(key: string): [string, string] {
  const parts = key.trim().split('#');
  if (parts.length !== 2 || !/^[^<>]{1,1024}$/.test(parts[0]) || !/^\d{1,128}$/.test(parts[1])) {
    throw new ApiError(502, 'school_response_invalid', '教务登录验证信息无效，请刷新验证码。', true);
  }
  return [parts[0], parts[1]];
}

export function encodeBjfuLogin(key: string, account: string, password: string): string {
  const [secret, shifts] = keyParts(key);
  const source = account + '%%%' + password;
  let encoded = '', offset = 0;
  for (let i = 0; i < source.length; i++) {
    encoded += source[i];
    if (i >= 20 || i >= shifts.length) continue;
    const end = Math.min(offset + Number(shifts[i]), secret.length);
    encoded += secret.slice(offset, end);
    offset = end;
  }
  return Buffer.from(encoded, 'utf8').toString('utf8');
}

function captchaMime(bytes: Uint8Array) {
  if (bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'image/jpeg';
  if (bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) return 'image/png';
  if (bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46) return 'image/gif';
  throw new ApiError(502, 'school_response_invalid', '学校未返回有效的验证码图片。', true);
}

function rejectIfLoginPage(html: string) {
  if (/验证码(?:错误|不正确|已失效)|随机码(?:错误|不正确)/.test(html)) {
    throw new ApiError(401, 'school_captcha_invalid', '教务验证码不正确，请获取新的验证码。');
  }
  if (/密码(?:错误|不正确)|用户名(?:或|和)密码|账号或密码/.test(html)) {
    throw new ApiError(401, 'school_credentials_invalid', '教务学号或密码不正确。');
  }
  if (/verifycode\.servlet|name\s*=\s*["']RANDOMCODE|请先登录|请重新登录|尚未登录|未登录/i.test(html)) {
    throw new ApiError(401, 'school_session_invalid', '学校未确认登录，请重新获取验证码。');
  }
}

export class BjfuCampus {
  private readonly challenges = new Map<string, PendingChallenge>();
  private readonly origin: string;
  private readonly requestOrigin: string;

  constructor(transport: 'https' | 'campus-http', private readonly request: typeof fetch = fetch, gatewayPort?: number) {
    this.origin = (transport === 'campus-http' ? 'http' : 'https') + '://newjwxt.bjfu.edu.cn';
    this.requestOrigin = gatewayPort === undefined ? this.origin : `http://127.0.0.1:${gatewayPort}`;
  }

  private async fetchPage(path: string, cookies: Cookies, body?: URLSearchParams, remainingRedirects = 0): Promise<Response> {
    const headers = new Headers();
    if (cookies.size) headers.set('cookie', [...cookies].map(([name, value]) => name + '=' + value).join('; '));
    if (body) {
      headers.set('referer', this.origin + '/');
      headers.set('content-type', 'application/x-www-form-urlencoded');
    }
    let response: Response;
    try {
      response = await this.request(this.requestOrigin + path, {
        method: body ? 'POST' : 'GET', body, headers,
        redirect: 'manual', signal: AbortSignal.timeout(upstreamTimeout),
      });
    } catch {
      throw new ApiError(503, 'school_unreachable', '当前服务无法连接北林本科教务。', true);
    }
    const location = response.headers.get('location');
    const redirect = remainingRedirects > 0 && [302, 303].includes(response.status) && location
      ? URL.parse(location, this.origin) : null;
    if (response.status === 429) throw new ApiError(429, 'school_busy', '学校教务请求过于频繁，请稍后再试。', true);
    if (!response.ok && !(redirect?.origin === this.origin && redirect.pathname.startsWith('/jsxsd/'))) {
      throw new ApiError(502, 'school_response_invalid', '学校教务服务返回异常，请刷新验证码。', true);
    }
    for (const raw of response.headers.getSetCookie()) {
      const [, name, value] = /^(JSESSIONID|SERVERID)=([^;\x00-\x20\x7f]{0,1024})(?:;|$)/.exec(raw) ?? [];
      if (!name) continue;
      if (value && !/;\s*max-age=0(?:;|$)/i.test(raw)) cookies.set(name, value);
      else cookies.delete(name);
    }
    if (redirect) {
      await response.body?.cancel().catch(() => undefined);
      return this.fetchPage(redirect.pathname + redirect.search, cookies, undefined, remainingRedirects - 1);
    }
    return response;
  }

  private async readSchoolBody(response: Response, maxBytes: number): Promise<Uint8Array> {
    try { return await readBytes(response, maxBytes); }
    catch { throw new ApiError(502, 'school_response_invalid', '未能读取学校教务响应。', true); }
  }

  private async readSchoolText(response: Response, maxBytes: number) {
    const bytes = await this.readSchoolBody(response, maxBytes);
    const charset = /charset\s*=\s*["']?(gbk|gb2312|gb18030)/i.test(response.headers.get('content-type') ?? '');
    return new TextDecoder(charset ? 'gb18030' : 'utf-8').decode(bytes);
  }

  async challenge(sessionId: string) {
    const now = Date.now();
    for (const [owner, current] of this.challenges) {
      if (current.expiresAt <= now) this.challenges.delete(owner);
    }
    const current = this.challenges.get(sessionId);
    if ((current && now - current.issuedAt < 2_000) || (!current && this.challenges.size >= maxChallenges)) {
      throw new ApiError(429, 'school_busy', '请稍候再刷新验证码。', true);
    }
    const pending: PendingChallenge = {
      id: randomUUID(), issuedAt: now, expiresAt: now + challengeLifetime, ready: false, cookies: new Map(),
    };
    this.challenges.set(sessionId, pending);
    try {
      const key = await this.fetchPage(challengePath, pending.cookies);
      keyParts(await this.readSchoolText(key, 4_096));
      const response = await this.fetchPage('/verifycode.servlet', pending.cookies);
      const bytes = await this.readSchoolBody(response, 64 * 1024);
      const mime = captchaMime(bytes);
      if (!pending.cookies.has('JSESSIONID') || this.challenges.get(sessionId) !== pending) {
        throw new ApiError(409, 'school_challenge_expired', '请重新获取教务验证码。');
      }
      pending.ready = true;
      return { challengeId: pending.id, expiresAt: pending.expiresAt, mime, image: Buffer.from(bytes).toString('base64') };
    } finally {
      if (!pending.ready && this.challenges.get(sessionId) === pending) this.challenges.delete(sessionId);
    }
  }

  async timetable(sessionId: string, input: Record<string, unknown>) {
    const { challengeId, account, password, captcha, semesterId } = input;
    if (typeof challengeId !== 'string' || typeof account !== 'string' || !/^[A-Za-z0-9]{5,24}$/.test(account.trim())
      || typeof password !== 'string' || !password || password.length > 256
      || typeof captcha !== 'string' || !/^[A-Za-z0-9]{4,8}$/.test(captcha.trim())
      || typeof semesterId !== 'string' || !/^\d{4}-\d{4}-[12]$/.test(semesterId)) {
      throw new ApiError(400, 'invalid_request', '请输入有效的学号、教务密码、验证码和学期。');
    }
    const pending = this.challenges.get(sessionId);
    if (!pending || !pending.ready || pending.id !== challengeId || pending.expiresAt <= Date.now()) {
      throw new ApiError(409, 'school_challenge_expired', '请重新获取教务验证码。');
    }
    this.challenges.delete(sessionId);
    const keyResponse = await this.fetchPage(challengePath, pending.cookies, new URLSearchParams());
    const key = await this.readSchoolText(keyResponse, 4_096);
    const data = new URLSearchParams({
      useDogCode: '', encoded: encodeBjfuLogin(key, account.trim(), password), RANDOMCODE: captcha.trim(),
    });
    const login = await this.fetchPage(loginPath, pending.cookies, data, 4);
    rejectIfLoginPage(await this.readSchoolText(login, 512 * 1024));
    const response = await this.fetchPage(timetablePath + '?xnxq01id=' + encodeURIComponent(semesterId), pending.cookies);
    const html = await this.readSchoolText(response, 2 * 1024 * 1024);
    rejectIfLoginPage(html);
    let parsed: ReturnType<typeof parseBjfuTimetable>;
    try { parsed = parseBjfuTimetable(html, semesterId); }
    catch { throw new ApiError(502, 'school_timetable_unverified', '无法确认学校返回的是所选学期的课表。', true); }
    const courses = parsed.courses.map(course => ({
      id: 'bjfu_' + createHash('sha256').update(JSON.stringify(course)).digest('hex'),
      ...course,
    }));
    return { semesterId, syncedAt: Date.now(), result: parsed.result, courses };
  }
}
