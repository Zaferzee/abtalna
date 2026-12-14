// Usage: BASE=http://localhost:5390 OUT=docs/screenshots/interactive-phishing-v4 ADMIN_PASS=<current admin password> CHROME=/path/to/chrome node tests/ui/interactive-phishing-acceptance.mjs
// Needs: npm i playwright-core; a Development database with the starter pack installed (AWT-002 published) and an administrator.
// Behavior of the AWT-002 interactive experience (WAEI Interactive Learning Engine), through the UI only:
// the correct decision path (safe consequence first, then "what if"), keyboard-only operation, progress kept across a reload
// and stage navigation, reduced motion, the hand-off to the official assessment (normal Start -> Take flow), no external
// request, no console error, no horizontal overflow at 1920/1440/768/390.
import { chromium } from 'playwright-core';
import fs from 'fs';
const base = process.env.BASE || 'http://localhost:5390', OUT = process.env.OUT || './out';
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

// an employee created by the administrator (normal UI)
const a = await page();
await login(a, 'admin', process.env.ADMIN_PASS || 'Admin#NewPass99', process.env.ADMIN_PASS || 'Admin#NewPass99');
const uname = 'waei.' + Date.now().toString(36);
await a.goto(base + '/Admin/Users/Create'); await a.fill('#Username', uname); await a.fill('#DisplayName', 'هند الشمري'); await a.fill('#Email', uname + '@gov.local');
await a.selectOption('#AuthSource', 'Local'); await a.fill('#Password', 'Employee#Pass123'); await a.click('main form button.btn-primary'); await a.waitForLoadState('networkidle');
await a.goto(base + '/Content'); await a.waitForLoadState('networkidle');
const id = await a.evaluate(() => { const l = [...document.querySelectorAll('a[href*="/Content/Details/"]')].find(x => x.textContent.includes('قبل أن تضغط')); return l ? +l.getAttribute('href').split('/').pop().split('?')[0] : 0; });
ok(id > 0, 'AWT-002 is listed for employees (id ' + id + ')');

const e = await page();
await login(e, uname, 'Employee#Pass123', 'Employee#NewPass99');
await e.goto(base + '/Content/Details/' + id); await e.waitForLoadState('networkidle');
ok(await e.evaluate(() => !!document.querySelector('[data-wl]') && document.documentElement.dir === 'rtl'), 'experience renders (RTL) instead of the standard reader');
ok(await e.evaluate(() => { const i = document.querySelector('.wl-photo img'); return i.complete && i.naturalWidth > 0 && i.alt.length > 10; }), 'opening photo loads, with alternative text');
ok(!(await e.evaluate(() => !!document.querySelector('[data-q-submit]'))), 'the official assessment is not embedded in the lesson');

// ---------------- keyboard only: choose with arrows, continue with Enter
await e.focus('[data-choice="link"]');
await e.keyboard.press('ArrowDown'); await e.keyboard.press('ArrowDown'); await e.keyboard.press('ArrowDown');
ok(await e.evaluate(() => document.querySelector('[data-choice="verify"]').getAttribute('aria-checked') === 'true' && document.activeElement.dataset.choice === 'verify'), 'keyboard: arrow keys move and select within the decision radiogroup');
await e.focus('[data-wl-stage="1"] [data-wl-next]'); await e.keyboard.press('Enter'); await e.waitForTimeout(400);
ok(await stage(e) === 2 && await e.evaluate(() => document.activeElement.id === 'wl-s2-h'), 'keyboard: Enter continues; focus moves to the new stage heading');
// investigate with the keyboard: Tab to the link, status bar shows the real destination on focus
await e.focus('.wl-insp[data-insp="link"]');
ok((await e.textContent('[data-wl-status-text]')).includes('account-verify.net'), 'focus on the link reveals its real destination in the status bar');
for (const k of ['link', 'sender']) { await e.focus(`.wl-insp[data-insp="${k}"]`); await e.keyboard.press('Enter'); }
ok(await e.textContent('[data-wl-found]') === '2' && await e.locator('.wl-evidence li').count() === 2, 'flags: 2 indicators found and explained in the evidence notebook');
ok(await e.isDisabled('[data-wl-stage="2"] [data-wl-next]'), 'gate: cannot continue before 3 indicators');

// ---------------- progress survives a reload
await e.reload(); await e.waitForLoadState('networkidle');
ok(await stage(e) === 2 && await e.textContent('[data-wl-found]') === '2' && await e.locator('.wl-insp.is-risk').count() === 2, 'reload: same stage, flags and evidence restored');
await e.click('.wl-insp[data-insp="attachment"]');
ok(!(await e.isDisabled('[data-wl-stage="2"] [data-wl-next]')), 'gate opens at 3 indicators');
await e.click('[data-wl-reveal]');
ok(await e.textContent('[data-wl-found]') === '5', 'reveal: the remaining indicators are shown and explained');
await e.click('[data-wl-stage="2"] [data-wl-next]'); await e.waitForTimeout(300);

// ---------------- consequence of the correct decision: safe path first, then "what if"
ok(await e.isVisible('[data-wl-track="safe"]') && (await e.textContent('[data-wl-s3-title]')).includes('أوقف'), 'consequence follows the learner decision (verify -> protection path)');
await e.waitForFunction(() => !document.querySelector('[data-wl-stage="3"] [data-wl-next]').disabled, null, { timeout: 15000 });
ok(await e.evaluate(() => document.querySelector('.wl-s3-net').classList.contains('is-safe')), 'colleague network shows protection');
await e.click('[data-wl-replay]');
await e.waitForFunction(() => !document.querySelector('[data-wl-tabs]').hidden, null, { timeout: 15000 });
ok(await e.isVisible('[data-wl-track="risk"]') && await e.evaluate(() => [...document.querySelectorAll('[data-wl-track="risk"] [data-variant]')].filter(li => !li.hidden).length === 1), 'what-if path shown once; tabs appear to compare both');
await e.screenshot({ path: `${OUT}/b-consequence-compare.png` });

// ---------------- stage navigation keeps state
await e.click('[data-wl-goto="1"]'); await e.waitForTimeout(250);
ok(await e.evaluate(() => document.querySelector('[data-choice="verify"]').getAttribute('aria-checked') === 'true'), 'going back to stage 1 keeps the decision');
await e.click('[data-wl-goto="3"]'); await e.click('[data-wl-stage="3"] [data-wl-next]'); await e.waitForTimeout(300);

// ---------------- challenge
await e.click('[data-wl-case="1"] [data-opt="open"]');
ok(await e.isVisible('[data-wl-case="1"] .wl-verdict.is-no') && await e.isVisible('[data-wl-case="1"] .wl-opt.is-correct'), 'wrong answer: explained, the better action highlighted, scan result revealed');
await e.click('[data-wl-case-next]'); await e.click('[data-wl-case="2"] [data-opt="at"]');
ok(await e.isVisible('[data-wl-case="2"] .wl-anat-mine'), 'link anatomy dissects the link the learner picked');
await e.click('[data-wl-case-next]'); await e.click('[data-wl-case="3"] [data-opt="call"]');
ok(!(await e.isDisabled('[data-wl-stage="4"] [data-wl-next]')), 'all three situations answered: continue');
await e.click('[data-wl-stage="4"] [data-wl-next]'); await e.waitForTimeout(900);
ok(await e.textContent('[data-wl-sum="found"]') === '3' && await e.isVisible('.wl-control') && (await e.textContent('.wl-control-text')).includes('التعامل الآمن مع خدمات البريد الإلكتروني') && await e.textContent('[data-wl-sum="cases"]') === '1' && (await e.textContent('[data-wl-sum="decision"]')).includes('تحقّقت'), 'training summary is correct (3 found, 1/3, verified); control 1-10-3-1 with its official text');
ok((await e.textContent('.wl-sum-note')).includes('لا تُحتسب'), 'training result is labelled as not part of the official grade');
ok(!(await overflow(e)), 'no horizontal overflow');

// ---------------- hand-off to the official assessment
if (await e.isVisible('.wl-ack-form')) {
  ok(await e.isDisabled('.wl-finish button'), 'acknowledgment required: assessment button waits for it');
  await e.check('.wl-ack-check input'); await Promise.all([e.waitForNavigation(), e.click('.wl-ack-form button')]); await e.waitForLoadState('networkidle');
  ok(await e.isVisible('.wl-ack.is-done') && await stage(e) === 5, 'acknowledgment recorded; the learner is back on stage 5');
}
await Promise.all([e.waitForURL(/\/Assessments\/Take\//), e.click('[data-wl-finish] button')]);
ok(await e.evaluate(() => !!document.querySelector('[data-q-submit]')), 'final button opens the official assessment (normal Start -> Take flow)');
await e.goto(base + '/Content/Details/' + id); await e.waitForLoadState('networkidle');
await e.click('[data-wl-goto="5"]');
ok((await e.textContent('[data-wl-finish] button')).includes('إكمال التقييم'), 'lesson offers to continue the in-progress assessment');

// ---------------- reduced motion: the scene is complete immediately
const r = await page({ reducedMotion: 'reduce' });
await login(r, uname, 'Employee#NewPass99', 'Employee#NewPass99');
await r.goto(base + '/Content/Details/' + id); await r.waitForLoadState('networkidle');
await r.evaluate(() => localStorage.clear()); await r.reload(); await r.waitForLoadState('networkidle');
await r.click('[data-choice="link"]'); await r.click('[data-wl-stage="1"] [data-wl-next]');
for (const k of ['sender', 'urgency', 'link']) await r.click(`.wl-insp[data-insp="${k}"]`);
await r.click('[data-wl-stage="2"] [data-wl-next]'); await r.waitForTimeout(200);
ok(await r.evaluate(() => [...document.querySelectorAll('[data-wl-track="risk"] .wl-timeline li:not([hidden])')].every(li => li.classList.contains('is-on')) && !document.querySelector('[data-wl-stage="3"] [data-wl-next]').disabled), 'reduced motion: consequence shown at once, no waiting');

// ---------------- four viewports
for (const [w, h] of [[1920, 1080], [1440, 900], [768, 1024], [390, 844]]) {
  const v = await page({ viewport: { width: w, height: h } });
  await login(v, uname, 'Employee#NewPass99', 'Employee#NewPass99');
  await v.goto(base + '/Content/Details/' + id); await v.waitForLoadState('networkidle');
  await v.evaluate(() => localStorage.clear()); await v.reload(); await v.waitForLoadState('networkidle'); await v.waitForTimeout(1200);
  const bad = [];
  if (await overflow(v)) bad.push(1);
  await v.screenshot({ path: `${OUT}/${w}-1-decision.png` });
  await v.click('[data-choice="link"]'); await v.click('[data-wl-stage="1"] [data-wl-next]'); await v.waitForTimeout(700);
  for (const k of ['sender', 'urgency', 'link', 'attachment']) await v.click(`.wl-insp[data-insp="${k}"]`);
  await v.mouse.move(2, 2); await v.waitForTimeout(400); if (await overflow(v)) bad.push(2);
  await v.screenshot({ path: `${OUT}/${w}-2-investigation.png` });
  await v.click('[data-wl-stage="2"] [data-wl-next]'); await v.waitForFunction(() => !document.querySelector('[data-wl-stage="3"] [data-wl-next]').disabled, null, { timeout: 15000 });
  await v.waitForTimeout(500); if (await overflow(v)) bad.push(3);
  await v.screenshot({ path: `${OUT}/${w}-3-consequence.png` });
  await v.click('[data-wl-stage="3"] [data-wl-next]'); await v.waitForTimeout(600);
  await v.click('[data-wl-scan]'); await v.click('[data-wl-case="1"] [data-opt="report"]'); await v.waitForTimeout(500); if (await overflow(v)) bad.push(4);
  await v.screenshot({ path: `${OUT}/${w}-4-challenge.png` });
  await v.click('[data-wl-case-next]'); await v.click('[data-wl-case="2"] [data-opt="real"]'); await v.click('[data-wl-case-next]'); await v.click('[data-wl-case="3"] [data-opt="call"]');
  await v.click('[data-wl-stage="4"] [data-wl-next]'); await v.waitForTimeout(1500); if (await overflow(v)) bad.push(5);
  await v.screenshot({ path: `${OUT}/${w}-5-reinforce.png` });
  ok(bad.length === 0, `${w}x${h}: five stages, no horizontal overflow` + (bad.length ? ' (stages ' + bad.join(',') + ')' : ''));
  await v.context().close();
}

ok(external.length === 0, 'no external request' + (external.length ? ': ' + external.slice(0, 3).join(', ') : ''));
ok(errs.length === 0, 'no console error, no failed request' + (errs.length ? ': ' + errs.slice(0, 3).join(' | ') : ''));
console.log('CHECKS ' + checks.filter(x => x.pass).length + '/' + checks.length);
fs.writeFileSync(`${OUT}/.checks.json`, JSON.stringify(checks, null, 1));
await b.close();
