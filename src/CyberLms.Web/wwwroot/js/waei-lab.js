/* WAEI Interactive Learning Engine (no dependencies, no network calls).
 * A lesson is a [data-wl] root with [data-wl-stage] sections; each stage may name a reusable component in
 * data-wl-component (decision, investigate, consequence, challenge, reinforce). The engine handles navigation, the step
 * bar, focus, announcements and the learner's progress, which is kept in this browser only (localStorage, per user and
 * content version) so the learner can go back and forth or return later without losing it. Nothing here touches the
 * official assessment: it is started through the normal assessment form at the end of the lesson. */
(function () {
  'use strict';
  var root = document.querySelector('[data-wl]');
  if (!root) return;
  var $ = function (s, el) { return (el || root).querySelector(s); };
  var $$ = function (s, el) { return Array.prototype.slice.call((el || root).querySelectorAll(s)); };
  var reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var key = root.getAttribute('data-wl-key');
  var stages = $$('[data-wl-stage]');
  var steps = $$('[data-wl-goto]');
  var live = $('[data-wl-live]');
  var names = steps.map(function (b) { var t = b.querySelector('.wl-step-t'); return t ? t.textContent : ''; });

  // ---------------------------------------------------------------- state (browser only)
  var blank = function () { return { stage: 1, max: 1, decision: null, flags: {}, revealed: false, seen: {}, cases: {}, caseIdx: 1 }; };
  var state = blank();
  try { var saved = JSON.parse(localStorage.getItem(key) || 'null'); if (saved && typeof saved === 'object') state = Object.assign(blank(), saved); } catch (e) { /* storage unavailable: start fresh */ }
  function save() { try { localStorage.setItem(key, JSON.stringify(state)); } catch (e) { /* ignore */ } }
  function announce(text) { if (!live) return; live.textContent = ''; setTimeout(function () { live.textContent = text; }, 60); }

  // ---------------------------------------------------------------- navigation
  var components = {};
  function gate(stageEl, ok) {
    var next = stageEl.querySelector('[data-wl-next]');
    if (next) next.disabled = !ok;
    var note = stageEl.querySelector('[data-wl-gate-note]');
    if (note) note.hidden = !!ok;
  }
  function stageEl(n) { return stages[n - 1]; }
  function go(n, opts) {
    opts = opts || {};
    n = Math.max(1, Math.min(stages.length, n));
    if (n > state.max + 0 && !opts.force) return;
    stages.forEach(function (s, i) {
      var on = i + 1 === n;
      s.hidden = !on;
      s.classList.toggle('is-entering', on && !reduced && !opts.silent);
    });
    state.stage = n; state.max = Math.max(state.max, n); save();
    steps.forEach(function (b, i) {
      var k = i + 1;
      b.disabled = k > state.max;
      b.classList.toggle('is-current', k === n);
      b.classList.toggle('is-done', k < state.max && k !== n);
      if (k === n) b.setAttribute('aria-current', 'step'); else b.removeAttribute('aria-current');
    });
    var bar = $('[data-wl-bar]'); if (bar) bar.style.width = (n / stages.length * 100) + '%';
    var comp = components[stageEl(n).getAttribute('data-wl-component')];
    if (comp && comp.enter) comp.enter();
    if (!opts.silent) {
      window.scrollTo({ top: 0, behavior: reduced ? 'auto' : 'smooth' });
      var h = stageEl(n).querySelector('h1[tabindex], h2[tabindex]');
      if (h) h.focus({ preventScroll: true });
      announce('المرحلة ' + n + ' من ' + stages.length + ': ' + (names[n - 1] || ''));
    }
  }
  root.addEventListener('click', function (e) {
    var t = e.target.closest('[data-wl-next],[data-wl-prev],[data-wl-goto],[data-wl-reset]');
    if (!t || t.disabled) return;
    if (t.hasAttribute('data-wl-next')) { state.max = Math.max(state.max, state.stage + 1); go(state.stage + 1); }
    else if (t.hasAttribute('data-wl-prev')) go(state.stage - 1);
    else if (t.hasAttribute('data-wl-goto')) go(+t.getAttribute('data-wl-goto'));
    else if (t.hasAttribute('data-wl-reset')) { try { localStorage.removeItem(key); } catch (e2) { /* ignore */ } location.hash = ''; location.reload(); }
  });

  // ---------------------------------------------------------------- 1. decision moment
  components.decision = (function () {
    var el = $('[data-wl-component="decision"]');
    if (!el) return null;
    var opts = $$('[data-choice]', el), hint = $('[data-wl-choice-hint]', el);
    var labels = { link: 'فتح الرابط وتسجيل الدخول', reply: 'الرد على الرسالة', attachment: 'فتح المرفق', verify: 'التحقق ثم الإبلاغ' };
    function paint() {
      opts.forEach(function (b) { var on = b.getAttribute('data-choice') === state.decision; b.setAttribute('aria-checked', on ? 'true' : 'false'); b.tabIndex = on || (!state.decision && b === opts[0]) ? 0 : -1; });
      if (state.decision && hint) hint.innerHTML = '<i class="bi bi-bookmark-check"></i> قرارك: <strong>' + labels[state.decision] + '</strong>. سنرى أثره في المرحلة الثالثة.';
      gate(el, !!state.decision);
    }
    function pick(b) { state.decision = b.getAttribute('data-choice'); state.seen = {}; save(); paint(); announce('اخترت: ' + labels[state.decision]); }
    opts.forEach(function (b, i) {
      b.addEventListener('click', function () { pick(b); });
      b.addEventListener('keydown', function (e) {
        var d = { ArrowDown: 1, ArrowLeft: 1, ArrowUp: -1, ArrowRight: -1 }[e.key];
        if (document.documentElement.dir !== 'rtl' && (e.key === 'ArrowLeft' || e.key === 'ArrowRight')) d = -d;
        if (!d) return;
        e.preventDefault();
        var nb = opts[(i + d + opts.length) % opts.length]; nb.focus(); pick(nb);
      });
    });
    paint();
    return { enter: paint };
  })();

  // ---------------------------------------------------------------- 2. investigation
  components.investigate = (function () {
    var el = $('[data-wl-component="investigate"]');
    if (!el) return null;
    var parts = $$('.wl-insp', el), total = +el.getAttribute('data-wl-total'), need = +el.getAttribute('data-wl-need');
    var list = $('[data-wl-evidence]', el), ring = $('[data-wl-ring]', el), found = $('[data-wl-found]', el), msg = $('[data-wl-nb-msg]', el);
    var reveal = $('[data-wl-reveal]', el), status = $('[data-wl-statusbar]', el), statusText = $('[data-wl-status-text]', el);
    var statusIdle = statusText ? statusText.textContent : '';
    function riskCount() { return Object.keys(state.flags).filter(function (k) { return state.flags[k] !== 'safe'; }).length; }
    function mark(b, how, animate) {
      var k = b.getAttribute('data-insp'), risk = b.getAttribute('data-kind') === 'risk';
      b.classList.add(risk ? 'is-risk' : 'is-safe');
      b.setAttribute('aria-pressed', 'true');
      var li = document.createElement('li');
      if (risk) {
        var n = Object.keys(state.flags).filter(function (x) { return state.flags[x] !== 'safe'; }).indexOf(k) + 1;
        b.setAttribute('data-mark', n);
        li.innerHTML = '<h4><i class="bi bi-exclamation-triangle-fill"></i> ' + esc(b.getAttribute('data-title')) + (how === 'revealed' ? ' <small>(كُشف)</small>' : '') + '</h4><p>' + esc(b.getAttribute('data-why')) + '</p>' + (b.getAttribute('data-check') ? '<p class="wl-check">' + esc(b.getAttribute('data-check')) + '</p>' : '');
      } else {
        b.setAttribute('data-mark', '✓');
        li.className = 'is-safe';
        li.innerHTML = '<h4><i class="bi bi-check-circle"></i> طبيعي: ' + esc(b.getAttribute('data-title')) + '</h4><p>' + esc(b.getAttribute('data-why')) + '</p>';
      }
      if (!animate) li.style.animation = 'none';
      list.insertBefore(li, list.firstChild);
    }
    function update() {
      var c = riskCount();
      found.textContent = c; ring.style.setProperty('--p', Math.round(c / total * 100));
      msg.textContent = c === 0 ? 'ابدأ بالمرسل: من هو فعلًا؟' : c < need ? 'أحسنت. ما زالت هناك مؤشرات أخرى.' : c < total ? 'يمكنك المتابعة، أو ابحث عن البقية.' : 'ممتاز، اكتشفت المؤشرات الخمسة كلها.';
      reveal.hidden = state.revealed || c >= total || Object.keys(state.flags).length < 2;
      gate(el, c >= need || state.revealed);
    }
    parts.forEach(function (b) {
      var k = b.getAttribute('data-insp');
      b.setAttribute('aria-pressed', 'false');
      b.addEventListener('click', function () {
        if (state.flags[k]) return;
        state.flags[k] = b.getAttribute('data-kind') === 'risk' ? 'found' : 'safe'; save();
        mark(b, state.flags[k], true); update();
        announce(b.getAttribute('data-kind') === 'risk' ? 'مؤشر خطر: ' + b.getAttribute('data-title') + '. ' + riskCount() + ' من ' + total : 'هذا جزء طبيعي: ' + b.getAttribute('data-title'));
      });
      var st = b.getAttribute('data-status');
      if (st && status) {
        var on = function () { statusText.textContent = st; status.classList.add('is-live'); };
        var off = function () { statusText.textContent = statusIdle; status.classList.remove('is-live'); };
        b.addEventListener('mouseenter', on); b.addEventListener('focus', on); b.addEventListener('mouseleave', off); b.addEventListener('blur', off);
      }
    });
    reveal.addEventListener('click', function () {
      state.revealed = true;
      parts.forEach(function (b) { var k = b.getAttribute('data-insp'); if (b.getAttribute('data-kind') === 'risk' && !state.flags[k]) { state.flags[k] = 'revealed'; mark(b, 'revealed', true); } });
      save(); update(); announce('كُشفت جميع المؤشرات الخمسة.');
    });
    // restore earlier progress (in the order it was found)
    Object.keys(state.flags).forEach(function (k) { var b = parts.filter(function (p) { return p.getAttribute('data-insp') === k; })[0]; if (b) mark(b, state.flags[k], false); });
    update();
    return { enter: update, found: function () { return Object.keys(state.flags).filter(function (k) { return state.flags[k] === 'found'; }).length; } };
  })();

  // ---------------------------------------------------------------- 3. consequence of the learner's own decision
  components.consequence = (function () {
    var el = $('[data-wl-component="consequence"]');
    if (!el) return null;
    var tabs = $('[data-wl-tabs]', el), title = $('[data-wl-s3-title]', el), recap = $('[data-wl-s3-recap]', el);
    var net = $('.wl-s3-net', el), netLabel = $('[data-wl-net-label]', el), replay = $('[data-wl-replay]', el), replayLabel = $('[data-wl-replay-label]', el);
    var timer = null, current = null;
    var recaps = {
      link: 'في لحظة القرار اخترت <strong>فتح الرابط وتسجيل الدخول</strong>. هذا ما كان سيحدث بعدها، دقيقة بدقيقة.',
      reply: 'في لحظة القرار اخترت <strong>الرد على الرسالة</strong>. الرد يذهب إلى المرسل نفسه، أي إلى المهاجم.',
      attachment: 'في لحظة القرار اخترت <strong>فتح المرفق</strong>. المرفق لم يكن كما بدا.',
      verify: 'في لحظة القرار اخترت <strong>التحقق ثم الإبلاغ</strong>. هذا ما حدث بعد قرارك.'
    };
    function primary() { return state.decision === 'verify' ? 'safe' : 'risk'; }
    function show(track, animate) {
      clearInterval(timer); current = track;
      $$('[data-wl-track]', el).forEach(function (p) { p.hidden = p.getAttribute('data-wl-track') !== track; });
      $$('[data-wl-tab]', el).forEach(function (t) { t.setAttribute('aria-selected', t.getAttribute('data-wl-tab') === track ? 'true' : 'false'); });
      var panel = $('[data-wl-track="' + track + '"]', el);
      var variant = state.decision && state.decision !== 'verify' ? state.decision : 'link';
      $$('[data-variant]', panel).forEach(function (li) { li.hidden = li.getAttribute('data-variant') !== variant; });
      var items = $$('.wl-timeline li', panel).filter(function (li) { return !li.hidden; });
      net.classList.remove('is-on', 'is-risk', 'is-safe'); net.classList.add('is-' + track);
      netLabel.innerHTML = track === 'risk' ? 'زملاؤك الـ<strong>86</strong> سيستلمون الرسالة من حسابك، وتبدو هذه المرة صادقة.' : 'زملاؤك الـ<strong>86</strong> محميون، لأن البلاغ وصل قبل أن يضغط أحد.';
      var done = function () { net.classList.add('is-on'); state.seen[track] = true; save(); controls(); gate(el, true); };
      items.forEach(function (li) { li.classList.remove('is-on'); });
      if (!animate || reduced) { items.forEach(function (li) { li.classList.add('is-on'); }); done(); return; }
      var i = 0;
      items[i++].classList.add('is-on');
      timer = setInterval(function () {
        if (i < items.length) { items[i++].classList.add('is-on'); }
        else { clearInterval(timer); done(); announce(track === 'risk' ? 'انتهى المشهد: انتشر الهجوم من حسابك.' : 'انتهى المشهد: بلاغك حمى زملاءك.'); }
      }, 1100);
    }
    function controls() {
      var p = primary(), other = p === 'risk' ? 'safe' : 'risk';
      var both = state.seen.risk && state.seen.safe;
      tabs.hidden = !both;
      replay.hidden = !state.seen[p] || both;
      replayLabel.textContent = p === 'risk' ? 'أعد المشهد بقرار أفضل' : 'شاهد ماذا لو فتحت الرابط';
      replay.setAttribute('data-target', other);
    }
    replay.addEventListener('click', function () { show(replay.getAttribute('data-target'), true); });
    $$('[data-wl-tab]', el).forEach(function (t) { t.addEventListener('click', function () { show(t.getAttribute('data-wl-tab'), false); }); });
    function enter() {
      var p = primary();
      title.textContent = p === 'risk' ? 'ضغطة واحدة… وهذا ما يحدث بعدها' : 'قرارك أوقف الهجوم';
      recap.innerHTML = recaps[state.decision] || recaps.link;
      gate(el, !!(state.seen.risk || state.seen.safe));
      controls();
      show(state.seen[p] ? (current || p) : p, !state.seen[p]);
    }
    return { enter: enter };
  })();

  // ---------------------------------------------------------------- 4. challenge
  components.challenge = (function () {
    var el = $('[data-wl-component="challenge"]');
    if (!el) return null;
    var cases = $$('[data-wl-case]', el), dots = $$('[data-wl-case-dot]', el), nextCase = $('[data-wl-case-next]', el);
    function show(n) {
      state.caseIdx = n; save();
      cases.forEach(function (c) { c.hidden = +c.getAttribute('data-wl-case') !== n; });
      dots.forEach(function (d) { var k = +d.getAttribute('data-wl-case-dot'), a = state.cases[k]; d.className = a ? (a === caseOf(k).getAttribute('data-answer') ? 'is-ok' : 'is-no') : (k === n ? 'is-current' : ''); });
      nextCase.hidden = !(state.cases[n] && n < cases.length);
      gate(el, cases.every(function (c) { return state.cases[c.getAttribute('data-wl-case')]; }));
    }
    function caseOf(k) { return cases[k - 1]; }
    function paint(c, chosen, animate) {
      var right = c.getAttribute('data-answer'), ok = chosen === right, v = $('[data-wl-verdict]', c);
      $$('.wl-opt', c).forEach(function (o) {
        var k = o.getAttribute('data-opt'); o.disabled = true;
        if (k === right) o.classList.add('is-correct'); else if (k === chosen) o.classList.add('is-wrong');
        if (k === chosen) o.setAttribute('aria-pressed', 'true');
      });
      v.className = 'wl-verdict ' + (ok ? 'is-ok' : 'is-no');
      v.innerHTML = '<h4><i class="bi ' + (ok ? 'bi-check-circle-fill' : 'bi-exclamation-circle-fill') + '"></i> ' + (ok ? 'تصرّف صحيح' : 'ليس التصرّف الأفضل') + '</h4><p>' + esc(v.getAttribute(ok ? 'data-ok' : 'data-no')) + '</p><p class="wl-rule">' + esc(v.getAttribute('data-rule')) + '</p>';
      if (!animate) v.style.animation = 'none';
      v.hidden = false;
      var scan = $('[data-wl-scan-result]', c); if (scan) scan.hidden = false;
      // link anatomy: when the learner picked a wrong link, dissect it next to the correct one
      var anat = $('[data-wl-anatomy]', c), mine = chosen && c.querySelector('[data-opt="' + chosen + '"][data-anat]');
      if (anat && mine && !ok && !$('.wl-anat-mine', anat)) {
        var p = mine.getAttribute('data-anat').split('|'), box = document.createElement('div');
        box.className = 'wl-anat-mine';
        box.innerHTML = '<h5>الرابط الذي اخترته: مالكه الحقيقي ليس جهتك</h5><div class="wl-anat-url" dir="ltr"><span class="wl-anat-scheme">' + esc(p[0]) + '</span><span class="wl-anat-sub">' + esc(p[1]) + '</span><span class="wl-anat-own">' + esc(p[2]) + '</span><span class="wl-anat-path">' + esc(p[3]) + '</span></div>';
        anat.appendChild(box);
      }
    }
    cases.forEach(function (c) {
      var n = +c.getAttribute('data-wl-case');
      $$('.wl-opt', c).forEach(function (o) {
        o.addEventListener('click', function () {
          if (state.cases[n]) return;
          state.cases[n] = o.getAttribute('data-opt'); save();
          paint(c, state.cases[n], true); show(n);
          announce(state.cases[n] === c.getAttribute('data-answer') ? 'تصرّف صحيح.' : 'ليس التصرّف الأفضل. اقرأ التوضيح.');
          var v = $('[data-wl-verdict]', c); if (v) v.scrollIntoView({ block: 'nearest', behavior: reduced ? 'auto' : 'smooth' });
        });
      });
      var scanBtn = $('[data-wl-scan]', c);
      if (scanBtn) scanBtn.addEventListener('click', function () { $('[data-wl-scan-result]', c).hidden = false; announce('الرمز يفتح update-portal.co وليس نطاق جهتك.'); });
      if (state.cases[n]) paint(c, state.cases[n], false);
    });
    nextCase.addEventListener('click', function () { show(state.caseIdx + 1); var h = $('[data-wl-case="' + state.caseIdx + '"] h3', el); if (h) { h.tabIndex = -1; h.focus(); } });
    return { enter: function () { show(state.caseIdx || 1); }, score: function () { return cases.filter(function (c) { return state.cases[c.getAttribute('data-wl-case')] === c.getAttribute('data-answer'); }).length; } };
  })();

  // ---------------------------------------------------------------- day: a sequence of short moments (decide, see the effect, retry)
  components.day = (function () {
    var el = $('[data-wl-component="day"]');
    if (!el) return null;
    var moments = $$('[data-wl-moment]', el), stops = $$('[data-wl-stop]', el), counter = $('[data-wl-rules]', el), nextBtn = $('[data-wl-moment-next]', el);
    var target = el.getAttribute('data-wl-rule-target') || 'ميثاقك';
    state.moments = state.moments || {};
    function rec(n) { return state.moments[n] || (state.moments[n] = { first: null, solved: false, tried: [] }); }
    function solvedCount() { return moments.filter(function (m) { return rec(m.getAttribute('data-wl-moment')).solved; }).length; }
    function show(n, focus) {
      state.momentIdx = n; save();
      moments.forEach(function (m) { m.hidden = +m.getAttribute('data-wl-moment') !== n; });
      var reached = 1; moments.forEach(function (m, i) { if (rec(i + 1).solved) reached = Math.max(reached, i + 2); });
      stops.forEach(function (s) {
        var k = +s.getAttribute('data-wl-stop'), r = rec(k);
        s.disabled = k > reached;
        s.className = 'wl-stop' + (k === n ? ' is-current' : '') + (r.solved ? (r.first === moments[k - 1].getAttribute('data-answer') ? ' is-ok' : ' is-learned') : '');
        if (k === n) s.setAttribute('aria-current', 'step'); else s.removeAttribute('aria-current');
      });
      counter.textContent = solvedCount();
      nextBtn.hidden = !(rec(n).solved && n < moments.length);
      gate(el, solvedCount() === moments.length);
      if (focus) { var h = moments[n - 1].querySelector('h3'); if (h) { h.tabIndex = -1; h.focus(); } }
    }
    function paint(m, opt, animate) {
      var n = +m.getAttribute('data-wl-moment'), right = m.getAttribute('data-answer'), r = rec(n), out = $('[data-wl-outcome]', m);
      var btn = m.querySelector('[data-opt="' + opt + '"]'), ok = opt === right;
      $$('.wl-opt', m).forEach(function (o) {
        var k = o.getAttribute('data-opt');
        o.classList.toggle('is-wrong', r.tried.indexOf(k) >= 0 && k !== right);
        o.classList.toggle('is-correct', r.solved && k === right);
        o.disabled = r.solved || r.tried.indexOf(k) >= 0;
      });
      out.className = 'wl-outcome ' + (ok ? 'is-ok' : 'is-no');
      out.innerHTML = ok
        ? '<h4><i class="bi bi-check-circle-fill"></i> قرار آمن</h4><p>' + esc(btn.getAttribute('data-why')) + '</p><p class="wl-rule-add"><i class="bi bi-journal-plus"></i> أُضيف إلى ' + target + ': «' + esc(m.getAttribute('data-rule')) + '»</p>'
        : '<h4><i class="bi bi-exclamation-circle-fill"></i> هذا القرار يعرّض الجهة للخطر</h4><p>' + esc(btn.getAttribute('data-why')) + '</p><button type="button" class="wl-btn wl-btn-ghost" data-wl-retry><i class="bi bi-arrow-counterclockwise"></i> جرّب قرارًا آخر</button>';
      if (!animate) out.style.animation = 'none'; else out.style.animation = '';
      out.hidden = false;
    }
    moments.forEach(function (m) {
      var n = +m.getAttribute('data-wl-moment');
      $$('.wl-opt', m).forEach(function (o) {
        o.addEventListener('click', function () {
          var r = rec(n), k = o.getAttribute('data-opt'), right = m.getAttribute('data-answer');
          if (r.solved || r.tried.indexOf(k) >= 0) return;
          if (!r.first) r.first = k;
          r.tried.push(k);
          if (k === right) r.solved = true;
          save(); paint(m, k, true); show(n);
          announce(k === right ? 'قرار آمن. أُضيف التزام جديد إلى ' + target + '.' : 'هذا القرار يعرّض الجهة للخطر. اقرأ السبب وجرّب قرارًا آخر.');
          var out = $('[data-wl-outcome]', m); if (out) out.scrollIntoView({ block: 'nearest', behavior: reduced ? 'auto' : 'smooth' });
        });
      });
      m.addEventListener('click', function (e) {
        if (!e.target.closest('[data-wl-retry]')) return;
        var out = $('[data-wl-outcome]', m); out.hidden = true;
        var first = $$('.wl-opt', m).filter(function (o) { return !o.disabled; })[0]; if (first) first.focus();
      });
      var r = rec(n);
      if (r.tried.length) paint(m, r.solved ? m.getAttribute('data-answer') : r.tried[r.tried.length - 1], false);
    });
    stops.forEach(function (s) { s.addEventListener('click', function () { show(+s.getAttribute('data-wl-stop'), true); }); });
    nextBtn.addEventListener('click', function () { show((state.momentIdx || 1) + 1, true); });
    return {
      enter: function () { show(state.momentIdx || 1); },
      solved: solvedCount,
      firstRight: function () { return moments.filter(function (m) { return rec(m.getAttribute('data-wl-moment')).first === m.getAttribute('data-answer'); }).length; },
      isSolved: function (n) { return rec(n).solved; }
    };
  })();

  // ---------------------------------------------------------------- charter: the commitments built during the day
  components.charter = (function () {
    var el = $('[data-wl-component="charter"]');
    if (!el) return null;
    function enter() {
      var day = components.day;
      $$('[data-wl-charter-item]', el).forEach(function (li) { li.classList.toggle('is-earned', !!(day && day.isSolved(+li.getAttribute('data-wl-charter-item')))); });
      var f = $('[data-wl-sum="first"]', el), s = $('[data-wl-sum="solved"]', el);
      if (f) f.textContent = day ? day.firstRight() : 0;
      if (s) s.textContent = day ? day.solved() : 0;
    }
    return { enter: enter };
  })();

  components.reinforce = (function () {
    var el = $('[data-wl-component="reinforce"]');
    if (!el) return null;
    function enter() {
      el.classList.add('is-revealed');
      var d = $('[data-wl-sum="decision"]', el), good = state.decision === 'verify';
      d.textContent = !state.decision ? '—' : good ? 'تحقّقت وأبلغت' : 'تفاعلت مع الرسالة، ثم تعلّمت أثرها';
      d.className = good ? 'is-good' : 'is-learn';
      $('[data-wl-sum="found"]', el).textContent = components.investigate ? components.investigate.found() : 0;
      $('[data-wl-sum="cases"]', el).textContent = components.challenge ? components.challenge.score() : 0;
    }
    return { enter: enter };
  })();

  function esc(s) { var d = document.createElement('div'); d.textContent = s || ''; return d.innerHTML; }

  go(Math.min(state.stage || 1, state.max || 1), { force: true, silent: true });
})();
