// Usage: BASE=http://localhost:5390 OUT=docs/screenshots/account-identity-v1 ADMIN_PASS=<current admin password> CHROME=/path/to/chrome node tests/ui/account-identity-acceptance.mjs
// Needs: npm i playwright-core; a Development database with the starter pack installed (AWT-003 published) and an administrator.
// AWT-003 «هاتفك يرن… هل توافق؟» through the UI only: six moments on a phone screen with retry after a wrong decision, the
// account protection card built from the decisions, progress kept across a reload, keyboard use, signing the charter when the item requires an acknowledgment
// (enabled by the administrator through the authoring wizard), the hand-off to the official assessment, no control reference
// on the employee page, no external request, no console error, no horizontal overflow at 1920/1440/768/390.
import { chromium } from 'playwright-core';
import fs from 'fs';
const base = process.env.BASE || 'http://localhost:5390', OUT = process.env.OUT || './out', ADMIN = process.env.ADMIN_PASS || 'Admin#NewPass99';
fs.mkdirSync(OUT, { recursive: true });
const b = await chromium.launch({ executablePath: process.env.CHROME || undefined, args: ['--no-sandbox'] });
const checks = [], errs = [], external = [];
const ok = (cond, what) => { checks.push({ what, pass: !!cond }); console.log((cond ? 'PASS ' : 'FAIL ') + what); };
const host = new URL(base).host;
async function page(opts = {}) {
  const c = await b.newContext({ viewport: { width: 1440, height: 900 }, locale: 'ar', ...opts }); const p = await c.newPage();
  p.on('pageerror', e => errs.push(p.url() + ' PAGEERR ' + e.message));
  p.on('console', m => { if (m.type() === 'error') errs.push(p.url() + ' ' + m.text()); });
  p.on('request', r => { const u = new URL(r.url()); if (!['data:', 'blob:'].includes(u.protocol) && u.host !== host) external.push(r.url()); });
  p.on('response', r => { if (r.status() >= 400) errs.push(r.status() + ' ' + r.url()); });
  return p;
}
async function login(p, u, pw, np) {
  await p.goto(base + '/Account/Login'); await p.fill('#Username', u); await p.fill('#Password', pw);
  await p.click('form[action="/Account/Login"] button.btn-primary'); await p.waitForLoadState('networkidle');
  if (p.url().includes('ChangePassword')) { await p.fill('#Current', pw); await p.fill('#New', np); await p.fill('#Confirm', np); await p.click('main button.btn-primary'); await p.waitForLoadState('networkidle'); }
}
const overflow = p => p.evaluate(() => document.documentElement.scrollWidth > innerWidth + 1);
const stage = p => p.evaluate(() => +[...document.querySelectorAll('[data-wl-stage]')].find(s => !s.hidden).dataset.wlStage);
const RIGHT = { 1: 'deny', 2: 'report', 3: 'hangup', 4: 'both', 5: 'phrase', 6: 'report' };

// administrator: find AWT-001, see the control guide, require the charter signature (acknowledgment) through the wizard
const a = await page();
await login(a, 'admin', ADMIN, ADMIN);
await a.goto(base + '/Content'); await a.waitForLoadState('networkidle');
const id = await a.evaluate(() => { const l = [...document.querySelectorAll('a[href*="/Content/Details/"]')].find(x => x.textContent.includes('حسابك هويتك الرقمية')); return l ? +l.getAttribute('href').split('/').pop().split('?')[0] : 0; });
ok(id > 0, 'AWT-003 is listed (id ' + id + ')');
await a.goto(base + `/Admin/Authoring/Basics/${id}`); await a.waitForLoadState('networkidle');
await a.click('.ref-guide summary');
ok((await a.textContent('.ref-guide')).includes('2-2-3'), 'administrator: control reference guide in the authoring wizard');
await a.screenshot({ path: `${OUT}/admin-reference-guide.png` });
await a.goto(base + `/Admin/Authoring/Acknowledgment/${id}`); await a.waitForLoadState('networkidle');
await a.check('#ack-yes', { force: true });
const ackText = a.locator('textarea[name="Statement"]');
if (await ackText.count()) await ackText.fill('أقر بأنني اطلعت على بطاقة حماية حسابي، وألتزم بحماية حسابي ورموز التحقق وفق سياسات الجهة.');
await a.click('button[name="go"][value="draft"]'); await a.waitForLoadState('networkidle');

// employee
const uname = 'acc.' + Date.now().toString(36);
await a.goto(base + '/Admin/Users/Create'); await a.fill('#Username', uname); await a.fill('#DisplayName', 'ريم القحطاني'); await a.fill('#Email', uname + '@gov.local');
await a.selectOption('#AuthSource', 'Local'); await a.fill('#Password', 'Employee#Pass123'); await a.click('main form button.btn-primary'); await a.waitForLoadState('networkidle');
const e = await page();
await login(e, uname, 'Employee#Pass123', 'Employee#NewPass99');
await e.goto(base + '/Content/Details/' + id); await e.waitForLoadState('networkidle');
ok(await e.evaluate(() => !!document.querySelector('[data-wl-component="day"]') && !!document.querySelector('.wl-phone')), 'AWT-003 opens as «هاتفك يرن… هل توافق؟» (phone screens)');
ok(!(await e.evaluate(() => /2-2-3|2-2|ECC/.test(document.body.innerText))), 'no control number or text on the employee page');
await e.focus('[data-wl-stage="1"] [data-wl-next]'); await e.keyboard.press('Enter'); await e.waitForTimeout(300);
ok(await stage(e) === 2, 'keyboard: the day starts');

// moment 1: a wrong decision is explained, then retried
await e.focus('[data-wl-moment="1"] [data-opt="approve"]'); await e.keyboard.press('Enter');
ok(await e.isVisible('[data-wl-moment="1"] .wl-outcome.is-no') && await e.isDisabled('[data-wl-moment="1"] [data-opt="approve"]'), 'wrong decision: the effect is explained, that option is spent');
await e.click('[data-wl-retry]'); await e.click('[data-wl-moment="1"] [data-opt="deny"]');
ok(await e.isVisible('[data-wl-moment="1"] .wl-outcome.is-ok') && (await e.textContent('[data-wl-moment="1"] .wl-rule-add')).includes('بطاقتك') && await e.textContent('[data-wl-rules]') === '1', 'retry: correct decision adds the first habit to the card');
await e.click('[data-wl-moment-next]'); await e.click('[data-wl-moment="2"] [data-opt="report"]');

// progress survives a reload
await e.reload(); await e.waitForLoadState('networkidle');
ok(await stage(e) === 2 && await e.textContent('[data-wl-rules]') === '2' && await e.isVisible('[data-wl-moment="2"] .wl-outcome.is-ok'), 'reload: same moment, decisions and charter kept');
for (const n of [3, 4, 5, 6]) { await e.click('[data-wl-moment-next]'); await e.click(`[data-wl-moment="${n}"] [data-opt="${RIGHT[n]}"]`); }
ok(!(await e.isDisabled('[data-wl-stage="2"] [data-wl-next]')) && await e.locator('.wl-stop.is-ok').count() === 5 && await e.locator('.wl-stop.is-learned').count() === 1, 'day complete: 5 right first time, 1 learned after a retry');
await e.click('[data-wl-stop="1"]');
ok(await e.isVisible('[data-wl-moment="1"]'), 'the day track revisits an earlier moment');
await e.click('[data-wl-stage="2"] [data-wl-next]'); await e.waitForTimeout(300);
ok(await e.locator('.wl-charter li.is-earned').count() === 6 && (await e.textContent('.wl-charter')).includes('ريم القحطاني'), 'protection card: six habits earned, in the employee\'s name');
ok(await e.textContent('[data-wl-sum="first"]') === '5' && (await e.textContent('.wl-sum-note')).includes('لا تُحتسب'), 'training summary 5/6 first time, not part of the official grade');

// signing the charter = the item's acknowledgment, then the official assessment
ok(await e.isDisabled('.wl-finish button'), 'assessment waits for the signature');
await e.check('.wl-ack-check input'); await Promise.all([e.waitForNavigation(), e.click('.wl-ack-form button')]); await e.waitForLoadState('networkidle');
ok(await stage(e) === 3 && await e.isVisible('.wl-ack.is-done'), 'card confirmed (recorded acknowledgment); the employee is back on the card');
await Promise.all([e.waitForURL(/\/Assessments\/Take\//), e.click('[data-wl-finish] button')]);
ok(await e.evaluate(() => !!document.querySelector('[data-q-submit]')), 'hand-off to the official assessment (normal Start -> Take flow)');
await a.goto(base + `/Admin/Reports/Acknowledgments?contentId=${id}&status=Acknowledged`); await a.waitForLoadState('networkidle');
ok((await a.textContent('main')).includes('ريم القحطاني'), 'the signature appears in the acknowledgment report');

// four viewports
for (const [w, h] of [[1920, 1080], [1440, 900], [768, 1024], [390, 844]]) {
  const v = await page({ viewport: { width: w, height: h } });
  await login(v, uname, 'Employee#NewPass99', 'Employee#NewPass99');
  await v.goto(base + '/Content/Details/' + id); await v.waitForLoadState('networkidle');
  await v.evaluate(() => localStorage.clear()); await v.reload(); await v.waitForLoadState('networkidle'); await v.waitForTimeout(900);
  const bad = []; if (await overflow(v)) bad.push(1);
  await v.screenshot({ path: `${OUT}/${w}-1-start.png` });
  await v.click('[data-wl-stage="1"] [data-wl-next]'); await v.waitForTimeout(400);
  await v.click('[data-wl-moment="1"] [data-opt="ignore"]'); await v.waitForTimeout(300); if (await overflow(v)) bad.push(2);
  await v.screenshot({ path: `${OUT}/${w}-2-moment-wrong.png` });
  await v.click('[data-wl-retry]'); await v.click('[data-wl-moment="1"] [data-opt="deny"]');
  for (const n of [2, 3, 4, 5, 6]) { await v.click('[data-wl-moment-next]'); await v.click(`[data-wl-moment="${n}"] [data-opt="${RIGHT[n]}"]`); if (n === 3) { await v.waitForTimeout(300); await v.screenshot({ path: `${OUT}/${w}-2-moment-call.png` }); } }
  await v.click('[data-wl-stage="2"] [data-wl-next]'); await v.waitForTimeout(600); if (await overflow(v)) bad.push(3);
  await v.screenshot({ path: `${OUT}/${w}-3-card.png` });
  ok(bad.length === 0, `${w}x${h}: three stages, no horizontal overflow` + (bad.length ? ' (stages ' + bad.join(',') + ')' : ''));
  await v.context().close();
}
ok(external.length === 0, 'no external request' + (external.length ? ': ' + external.slice(0, 3).join(', ') : ''));
ok(errs.length === 0, 'no console error, no failed request' + (errs.length ? ': ' + errs.slice(0, 3).join(' | ') : ''));
console.log('CHECKS ' + checks.filter(x => x.pass).length + '/' + checks.length);
fs.writeFileSync(`${OUT}/.checks.json`, JSON.stringify(checks, null, 1));
await b.close();
