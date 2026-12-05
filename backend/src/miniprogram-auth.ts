import { createHmac } from 'node:crypto';
import { betterAuth } from 'better-auth';
import { APIError, createAuthEndpoint } from 'better-auth/api';
import { setSessionCookie } from 'better-auth/cookies';
import { actorForSession, auth, type BackendEnv } from './auth';
import { authSchema } from './auth-schema';
import { atomic, guard, sessionGuard, statement } from './db';
import { ApiError, readJSON } from './http';
import { deleteAccountForActor, ensureGeneralCampus } from './identity';

const basePath = '/v1/miniprogram/auth';
export const WECHAT_PROVIDER = 'wechat-miniprogram';
const instances = new WeakMap<BackendEnv['DB'], ReturnType<typeof createAuth>>();

function config(env: BackendEnv) {
  const appId = env.WECHAT_MINIPROGRAM_APP_ID;
  const appSecret = env.WECHAT_MINIPROGRAM_APP_SECRET;
  const authSecret = env.AUTH_SECRET;
  if (env.ENVIRONMENT !== 'staging' || !appId || !/^wx[a-f0-9]{16}$/.test(appId)
    || !appSecret || !authSecret || authSecret.length < 32) {
    throw new ApiError(503, 'wechat_unavailable', '微信测试登录尚未配置。');
  }
  return { appId, appSecret, authSecret, issuer: WECHAT_PROVIDER + ':' + appId };
}

async function exchangeCode(settings: ReturnType<typeof config>, code: unknown) {
  if (typeof code !== 'string' || !/^[a-zA-Z0-9_-]{1,256}$/.test(code)) {
    throw new ApiError(400, 'invalid_wechat_code', '微信登录凭证无效，请重试。');
  }
  const url = new URL('https://api.weixin.qq.com/sns/jscode2session');
  url.search = new URLSearchParams({
    appid: settings.appId, secret: settings.appSecret, js_code: code, grant_type: 'authorization_code',
  }).toString();
  let reply: { errcode?: number; openid?: unknown } | null;
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(6000), redirect: 'error' });
    if (!response.ok) throw new Error('upstream response');
    reply = await response.json() as typeof reply;
  } catch {
    throw new ApiError(502, 'wechat_unreachable', '暂时无法访问微信登录服务，请稍后重试。', true);
  }
  if (reply?.errcode === 40029 || reply?.errcode === 40163) {
    throw new ApiError(401, 'invalid_wechat_code', '微信登录凭证已失效，请重试。');
  }
  if (reply?.errcode === 45011) throw new ApiError(429, 'wechat_rate_limited', '微信登录过于频繁，请稍后重试。', true);
  if ((reply?.errcode && reply.errcode !== 0) || typeof reply?.openid !== 'string' || !/^[a-zA-Z0-9_-]{1,128}$/.test(reply.openid)) {
    throw new ApiError(502, 'wechat_exchange_failed', '微信登录服务暂未确认身份，请稍后重试。', true);
  }
  return reply.openid;
}

function owner(env: BackendEnv, issuer: string, openId: string) {
  return env.DB.prepare('SELECT userId FROM identity_account WHERE issuer=? AND accountId=?')
    .bind(issuer, openId).first<{ userId: string }>();
}

async function identify(env: BackendEnv, request: Request) {
  const settings = config(env);
  const body = await readJSON(request, 2048);
  const action = body.action;
  if (action !== 'resume' && action !== 'register' && action !== 'link') {
    throw new ApiError(400, 'invalid_request', '微信登录操作无效。');
  }
  const existing = action === 'link'
    ? await auth(env).api.getSession({ headers: request.headers, query: { disableRefresh: true } })
    : null;
  if (action === 'link' && (!existing || existing.user.isAnonymous || !existing.user.emailVerified)) {
    throw new ApiError(401, 'account_proof_required', '请先验证已有 MyLeafy 账号。');
  }
  const { issuer } = settings;
  const openId = await exchangeCode(settings, body.code);
  const linked = await owner(env, issuer, openId);
  if (linked) {
    if (existing && existing.user.id !== linked.userId) {
      throw new ApiError(409, 'wechat_already_linked', '此微信已绑定其他 MyLeafy 账号。');
    }
    return linked.userId;
  }
  if (action === 'resume') return null;

  const userId = existing?.user.id ?? crypto.randomUUID();
  const now = Date.now();
  const eduId = userId.toUpperCase();
  const createOrVerify = existing
    ? [sessionGuard(env.DB, userId, existing.session.id),
      guard(env.DB, 'NOT EXISTS(SELECT 1 FROM identity_account WHERE userId=? AND issuer=?)', [userId, issuer])]
    : [statement(env.DB, `INSERT INTO identity_user (id,name,email,emailVerified,createdAt,updatedAt,isAnonymous)
       VALUES(?,?,?,0,?,?,0)`, [userId, '微信用户', userId + '@wx.myleafy.invalid', now, now])];
  try {
    await atomic(env.DB, [...createOrVerify, ensureGeneralCampus(env.DB), statement(env.DB, `INSERT INTO identity_account
      (id,issuer,accountId,providerId,userId,createdAt,updatedAt) VALUES(?,?,?,?,?,?,?)`,
    [crypto.randomUUID(), issuer, openId, WECHAT_PROVIDER, userId, now, now]),
    statement(env.DB, `INSERT INTO profiles (id,campus_id,edu_id,nickname,display_name)
      SELECT ?,'general',?,'',? WHERE NOT EXISTS(SELECT 1 FROM profile_auth_links WHERE auth_user_id=?)
      ON CONFLICT(campus_id,edu_id) DO NOTHING`, [crypto.randomUUID(), eduId, existing?.user.name || '微信用户', userId]),
    statement(env.DB, `INSERT INTO profile_auth_links (auth_user_id,profile_id,campus_id,edu_id)
      SELECT ?,id,'general',edu_id FROM profiles WHERE campus_id='general' AND edu_id=?
      ON CONFLICT(auth_user_id) DO NOTHING`, [userId, eduId]),
    ]);
  } catch (error) {
    if (!(error instanceof ApiError) || error.code !== 'state_conflict') throw error;
    const concurrent = await owner(env, issuer, openId);
    if (concurrent && (!existing || concurrent.userId === existing.user.id)) return concurrent.userId;
    const alreadyLinked = existing && await env.DB.prepare('SELECT 1 FROM identity_account WHERE userId=? AND issuer=?')
      .bind(userId, issuer).first();
    if (concurrent || alreadyLinked) throw new ApiError(409, 'wechat_already_linked', '该微信或 MyLeafy 账号已绑定。');
    throw error;
  }
  return userId;
}

function eligible(env: BackendEnv, userId: string) {
  return env.DB.prepare(`SELECT 1 AS ok FROM auth_users WHERE id=? AND (banned_until IS NULL OR banned_until<=?)`)
    .bind(userId, new Date().toISOString().replace('Z', '000Z')).first<{ ok: number }>();
}

function createAuth(env: BackendEnv) {
  const { authSecret, issuer } = config(env);
  const schema = authSchema(async () => {});
  const signIn = createAuthEndpoint('/sign-in', { method: 'POST', disableBody: true }, async ctx => {
    if (!ctx.request) throw new APIError('BAD_REQUEST', { code: 'invalid_request' });
    try {
      const userId = await identify(env, ctx.request);
      if (!userId) return ctx.json({ state: 'unregistered' as const });
      if (!await eligible(env, userId)) throw new ApiError(403, 'forbidden', '账号暂不可用。');
      const user = await ctx.context.internalAdapter.findUserById(userId);
      if (!user) throw new ApiError(409, 'state_conflict', '账号状态已变更，请重试。');
      const session = await ctx.context.internalAdapter.createSession(userId);
      if (!session) throw new ApiError(503, 'wechat_unavailable', '微信会话暂时不可用。');
      await setSessionCookie(ctx, { session, user });
      return ctx.json({ state: 'ready' as const, userId });
    } catch (error) {
      if (error instanceof ApiError) {
        ctx.setStatus(error.status as Parameters<typeof ctx.setStatus>[0]);
        return ctx.json({ code: error.code, message: error.message });
      }
      throw error;
    }
  });
  return betterAuth({
    ...schema,
    basePath,
    baseURL: env.API_ORIGIN,
    secret: createHmac('sha256', authSecret).update(issuer).digest('hex'),
    database: env.DB.authNative,
    session: { ...schema.session, expiresIn: 7 * 86400 },
    emailAndPassword: { enabled: false },
    trustedOrigins: [env.API_ORIGIN],
    advanced: { cookiePrefix: 'myleafy_wx', database: { generateId: 'uuid' }, ipAddress: { ipAddressHeaders: ['x-leafy-client-ip'] } },
    plugins: [...schema.plugins, { id: WECHAT_PROVIDER, endpoints: { signInWechat: signIn } }],
  });
}

export function miniAuth(env: BackendEnv) {
  config(env);
  let instance = instances.get(env.DB);
  if (!instance) {
    instance = createAuth(env);
    instances.set(env.DB, instance);
  }
  return instance;
}

export async function miniSession(env: BackendEnv, request: Request) {
  const session = await miniAuth(env).api.getSession({ headers: request.headers, query: { disableRefresh: true } });
  if (!session || !await eligible(env, session.user.id)) throw new ApiError(401, 'unauthenticated', '请重新登录微信账号。');
  return session;
}

export async function deleteMiniAccount(env: BackendEnv, request: Request) {
  const { issuer } = config(env);
  const session = await miniSession(env, request);
  const openId = await exchangeCode(config(env), (await readJSON(request, 2048)).code);
  const userId = session.user.id;
  if ((await owner(env, issuer, openId))?.userId !== userId) {
    throw new ApiError(403, 'account_proof_required', '当前微信身份与账号不一致。');
  }
  const profile = await env.DB.prepare('SELECT 1 FROM profile_auth_links WHERE auth_user_id=?').bind(userId).first();
  if (profile) return deleteAccountForActor(env, await actorForSession(env, session));
  await atomic(env.DB, [
    sessionGuard(env.DB, userId, session.session.id),
    guard(env.DB, 'NOT EXISTS(SELECT 1 FROM profile_auth_links WHERE auth_user_id=?)', [userId]),
    statement(env.DB, 'DELETE FROM identity_user WHERE id=?', [userId]),
  ]);
  return { deleted: true };
}
