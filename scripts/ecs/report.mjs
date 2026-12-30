// Run on ECS so the delivery key and recipient never enter Actions logs.
import { readFileSync } from 'node:fs';

const [run, attempt, commit, site, digest, install, checks, evidence, routes] = process.argv.slice(2);
const recipient = readFileSync('/etc/myleafy/deployment-recipient', 'utf8').trim();
const { EMAIL_API_KEY, EMAIL_FROM } = process.env;
if (!EMAIL_API_KEY || !EMAIL_FROM || !/^[^\s@,]+@[^\s@,]+$/.test(recipient)) {
  throw new Error('Deployment mail is not configured');
}
const ok = [install, checks, evidence].every(value => value === 'success');
const label = {success: '通过', failure: '失败', skipped: '未执行', cancelled: '已取消'};
const subject = `MyLeafy 生产发布${ok ? '验收通过' : '需要检查'} · ${commit.slice(0, 8)}`;
const text = [
  subject,
  `后端 ${commit}\n网站 ${site}\n归档 SHA-256 ${digest}`,
  `归档校验及安装　${label[install]}\nCaddy 同步和公网验收　${label[checks]}\n验收记录上传　${label[evidence]}`,
  checks === 'success'
    ? `Caddy ${routes === 'unchanged' ? '配置一致，无需重载' : '已校验并热加载 ' + routes}。网站和 API 版本一致，首页、后台入口、校历、作息页及两张原图与归档一致。未登录访问管理接口返回 401。`
    : '无法确认全部线上检查通过。请查看工作流中失败的步骤，核对当前应用版本与 Caddy 恢复结果。应用和数据库不会自动回退。',
  '验收不使用真实学生或管理员账号，不包含真机操作。',
  `https://github.com/IsaacHuo/MyLeafy/actions/runs/${run}/attempts/${attempt}`
].join('\n\n');
const response = await fetch('https://api.resend.com/emails', {
  method: 'POST', signal: AbortSignal.timeout(20000),
  headers: {
    Authorization: `Bearer ${EMAIL_API_KEY}`, 'Content-Type': 'application/json',
    'Idempotency-Key': `myleafy-production-${run}-${attempt}`
  },
  body: JSON.stringify({from: EMAIL_FROM, to: [recipient], subject, text})
});
if (!response.ok || !(await response.json()).id) throw new Error('Mail provider rejected report: ' + response.status);
console.log('accepted');
