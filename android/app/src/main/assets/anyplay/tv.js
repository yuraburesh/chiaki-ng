/* AnyPlay для телевізорів: керування пультом (стрілки, OK, «Назад») і підсвічування вибраної кнопки.
   Вмикається сам на телевізорах (програма AnyPlay на Android TV, Google TV і Fire TV додає до назви браузера «AnyPlayTV»;
   Samsung Tizen, LG webOS, інші Smart TV) або з ?tv=1 в адресі. Нічого не змінює на телефонах і комп'ютерах.
   Джерело — chiaki-ng android/app/src/main/assets/anyplay/tv.js; у бот його копіює tools/sync_app_page.py. */
(function () {
  var ua = navigator.userAgent || '';
  var isTV = !!window.__anyplayTvApp || /AnyPlayTV|SMART-TV|SmartTV|Tizen|Web0S|webOS|NetCast|HbbTV|AFTB|AFTS|AFTM|BRAVIA|Android TV|GoogleTV|CrKey|VIDAA|Hisense|Philips|TV Safari/i.test(ua) ||
    /[?&#]tv=1/.test(location.href);
  try { if (/[?&#]tv=1/.test(location.href)) sessionStorage.setItem('anyplay_tv', '1'); if (sessionStorage.getItem('anyplay_tv') === '1') isTV = true; } catch (e) {}
  if (!isTV || window.__anyplayTV) return;
  window.__anyplayTV = true;

  var K = { left: [37], up: [38], right: [39], down: [40], ok: [13, 32], back: [10009, 461, 8, 27, 4] };
  function is(k, n) { return K[n].indexOf(k) >= 0; }

  // стиль: вибране піднімається до тебе, як картка в руці: більше, з тінню, легким 3D-нахилом і відблиском.
  // Нахил іде за рухом (стрілка вправо — картка повертається вправо), а потім картка ледь «дихає», поки вибрана.
  var X2 = window.__anyplayTvScale === 2;
  // розмір екрана в пікселях вікна (getBoundingClientRect рахує в них). На Apple TV (x2) innerWidth/innerHeight
  // сторінці підмінено на половину (див. TVWeb tvStart), тож беремо розмір кореня
  function VW() { return document.documentElement.clientWidth || innerWidth; }
  function VH() { return document.documentElement.clientHeight || innerHeight; }
  var css = document.createElement('style');
  css.textContent =
    // на великому екрані (1080p у пікселях сторінки) — трохи більше, щоб читалось з дивана; Android TV і так дає 960×540
    (innerWidth >= 1400 && !window.__anyplayTvApp ? 'html.anyplay-tv{zoom:1.15}' : '') +
    '.anyplay-tv *{cursor:none!important}' +
    // з дивана бліді написи не читаються: на телевізорі другорядний текст і рамки яскравіші
    'html.anyplay-tv{--mute:#ffffffdb;--faint:#ffffffb8;--edge:#ffffff70;--hair:#ffffff38;--panel:#ffffff17}' +
    // вкладки вгорі щільніші (усі 7 вміщаються будь-якою мовою поруч з іменем) і яскравіші
    '.anyplay-tv .nav button{padding-left:7px!important;padding-right:7px!important;letter-spacing:.7px!important;opacity:.82}.anyplay-tv .nav button.on{opacity:1}' +
    // 195: підпис під назвою вужчий (російською «Управление» обрізалось на літеру), а рядки вибору не торкаються рамки
    '.anyplay-tv .brand span{letter-spacing:.4px}.anyplay-tv .opt{padding-left:12px;padding-right:12px}' +
    '.anyplay-tv :focus{outline:none}' +
    '.anyplay-tv .tile,.anyplay-tv .btn,.anyplay-tv .row.click,.anyplay-tv .card{transition:transform .2s cubic-bezier(.2,.8,.2,1),box-shadow .2s ease}' +
    // рамка вибраного — тінню, а не outline: тінь іде по заокругленню кутів (outline на Apple TV давав квадратні кути, 23.12)
    '.anyplay-tv .tv-focus{outline:none!important;transform:scale(var(--tv-s,1.1));-webkit-font-smoothing:antialiased;' +
    // рамка всередині (inset): її не обрізає смуга вкладок чи список з прокруткою (CRM, 23.12)
    'box-shadow:inset 0 0 0 3px #8fe3ff,0 14px 30px rgba(0,0,0,.45),0 0 22px rgba(143,227,255,.45),inset 0 0 0 999px rgba(143,227,255,.09)!important}' +
    '.anyplay-tv [role=tab].tv-focus,.anyplay-tv #nav button.tv-focus{--tv-s:1;transform:none;background:rgba(143,227,255,.16);border-radius:10px}' +
    // кнопки й рядки — менше збільшення; вкладки вгорі — без збільшення (смуга вкладок обрізала б), лише підсвічування
    '.anyplay-tv .btn.tv-focus,.anyplay-tv button.tv-focus:not(.tile){--tv-s:1.07}.anyplay-tv .row.tv-focus{--tv-s:1.03}' +
    '.anyplay-tv .nav button.tv-focus{--tv-s:1;transform:none;opacity:1;background:rgba(143,227,255,.16);border-radius:10px;box-shadow:0 0 18px rgba(143,227,255,.45)!important}' +
    // підказка керування внизу
    '#tv-hint{position:fixed;left:50%;bottom:14px;transform:translateX(-50%);z-index:9999;padding:7px 16px;border-radius:999px;background:rgba(20,14,34,.82);' +
    'color:#f5f3f7;font:500 13px/1.3 Inter,system-ui,sans-serif;letter-spacing:.3px;white-space:nowrap;box-shadow:0 6px 20px rgba(0,0,0,.35);transition:opacity .5s;pointer-events:none}' +
    '#tv-hint b{color:#8fe3ff;font-weight:600}' +
    '@media (prefers-reduced-motion:reduce){.anyplay-tv .tv-focus{transform:scale(var(--tv-s,1.05))}tv-shine{display:none}}' +
    (X2 ?
      // Apple TV (-tvfit x2): сторінка 960×540 збільшує себе сама, і рушій малює текст у повній роздільності екрана.
      // Окремі шари (3D, fixed, анімації transform/opacity) рушій малює в 1x і розтягує — тоді мильно все, тож їх тут немає:
      // нахил картки — плоский перекіс замість 3D, fixed — absolute (body сам займає весь екран і не прокручується).
      'html.anyplay-tv{overflow:hidden}' +
      'html.anyplay-tv>body{width:50vw!important;height:50vh!important;min-height:0!important;overflow:hidden!important;transform:scale(2);transform-origin:0 0}' +
      '.anyplay-tv *{-webkit-overflow-scrolling:auto!important;animation:none!important;transition-property:box-shadow,left,background-color,color,border-color!important}' +
      '.anyplay-tv #sheet,.anyplay-tv #mapOv,.anyplay-tv #tv-hint{position:absolute!important}' +
      '.anyplay-tv .nav button.tv-focus{transform:none}' +
      // 23.12: розмита тінь навколо вибраного на Apple TV обрізалась квадратом (старий рушій перемальовує лише старий прямокутник
      // кнопки, коли вона водночас збільшується). Тут усе малюємо всередині кнопки: рамка, підсвічування; зовні нічого.
      '.anyplay-tv .tv-focus,.anyplay-tv .nav button.tv-focus,.anyplay-tv .padfocus{box-shadow:inset 0 0 0 3px #8fe3ff,inset 0 0 0 999px rgba(143,227,255,.13)!important}' +
      '.anyplay-tv *{transition-property:left,background-color,color,border-color!important}'
    : '');
  (document.head || document.documentElement).appendChild(css);
  // x2: сторінка займає півекрана в пікселях вікна (50vw×50vh, потім scale 2), тож vh і vw у стилях сторінки вдвічі менші
  function halveVp() {
    var re = /(-?\d*\.?\d+)(d|s|l)?(vh|vw|vmin|vmax)\b/g;
    var fix = function (t) { return t.replace(re, function (m, n, p, u) { return (+n / 2) + (p || '') + u; }); };
    var walk = function (rules) {
      for (var i = 0; i < rules.length; i++) {
        var r = rules[i];
        if (r.cssRules && !r.style) walk(r.cssRules);
        else if (r.style && /v(h|w|min|max)\b/.test(r.style.cssText)) r.style.cssText = fix(r.style.cssText);
      }
    };
    for (var i = 0; i < document.styleSheets.length; i++) {
      var sh = document.styleSheets[i];
      if (halved.indexOf(sh) >= 0 || sh.ownerNode === css) continue;
      halved.push(sh);
      try { walk(sh.cssRules); } catch (e) {}
    }
  }
  var halved = [];
  if (X2) { halveVp(); addEventListener('load', halveVp); }
  document.documentElement.classList.add('anyplay-tv');

  // що можна вибрати пультом
  var SEL = 'button,a[href],input:not([type=hidden]),select,textarea,[onclick],[role=button],[tabindex]:not([tabindex="-1"]),[data-tv],.btn,.tile,.card,label[for]';
  function visible(el) {
    if (!el || el.disabled) return false;
    var r = el.getBoundingClientRect();
    if (r.width < 6 || r.height < 6) return false;
    if (r.bottom < 0 || r.right < 0 || r.top > VH() || r.left > VW()) {
      // поза екраном теж можна, якщо сторінка прокручується; але не приховане
    }
    var s = getComputedStyle(el);
    if (s.visibility === 'hidden' || s.display === 'none' || s.pointerEvents === 'none') return false;
    // прозоре — сховане, якщо лише не з'являється саме зараз (картки виринають після оновлення екрана)
    if (+s.opacity === 0 && !(el.getAnimations && el.getAnimations({ subtree: false }).length)) return false;
    // елемент має бути зверху (не під модальним вікном)
    var cx = Math.min(Math.max(r.left + r.width / 2, 1), VW() - 1), cy = Math.min(Math.max(r.top + r.height / 2, 1), VH() - 1);
    if (r.top >= 0 && r.bottom <= VH()) {
      var top = document.elementFromPoint(cx, cy);
      if (top && top !== el && !el.contains(top) && !top.contains(el)) return false;
    }
    return true;
  }
  function items() {
    var all = [].slice.call(document.querySelectorAll(SEL)), out = [];
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      // вкладені кнопки всередині картки: беремо найглибшу
      if (out.length && el.contains(out[out.length - 1])) continue;
      if (visible(el)) out.push(el);
    }
    return out;
  }
  var cur = null, lastDir = '';
  // «підпис» елемента: щоб після оновлення екрана (сторінка перемальовує картки) лишитись на тій самій кнопці
  function sig(el) {
    if (!el) return '';
    var d = el.dataset || {};
    return d.act ? 'a:' + d.act + ':' + (d.arg || '') : d.tab ? 't:' + d.tab + (el.closest && el.closest('#nav') ? ':nav' : '') : el.id ? '#' + el.id
      : (el.tagName + ':' + (el.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 40));
  }
  function bySig(sg, list) {
    if (!sg) return null;
    for (var i = 0; i < list.length; i++) if (sig(list[i]) === sg) return list[i];
    return null;
  }
  var lastSig = '', mem = {}, lastPos = null;
  // кнопка, що зникла (список перемальовано, наприклад відкрили чат у CRM): найближча до місця, де вона була,
  // але не вкладки вгорі — інакше фокус «стрибав» на першу вкладку
  function nearest(l) {
    if (!lastPos) return null;
    var best = null, bd = 1e12;
    for (var i = 0; i < l.length; i++) {
      if (inNav(l[i])) continue;
      var r = l[i].getBoundingClientRect(), dx = r.left + r.width / 2 - lastPos.x, dy = r.top + r.height / 2 - lastPos.y, d = dx * dx + dy * dy;
      if (d < bd) { bd = d; best = l[i]; }
    }
    return best;
  }
  function viewKey() { try { if (typeof view === 'string') return view; } catch (e) {} return location.pathname + location.hash; }
  function inNav(el) { return !!(el && el.closest && el.closest('#nav')); }
  function focusEl(el, noScroll, quiet) {
    if (cur) { cur.classList.remove('tv-focus'); cur.style.removeProperty('--rx'); cur.style.removeProperty('--ry'); var o = cur.querySelector(':scope > tv-shine'); if (o) o.remove(); }
    cur = el;
    if (!el) return;
    el.classList.add('tv-focus');
    lastSig = sig(el);
    try { var lr = el.getBoundingClientRect(); lastPos = { x: lr.left + lr.width / 2, y: lr.top + lr.height / 2 }; } catch (e) {}
    if (!inNav(el)) mem[viewKey()] = lastSig;
    try { el.focus({ preventScroll: true }); } catch (e) {}
    if (!noScroll) {
      var r = el.getBoundingClientRect();
      if (r.top < 80 || r.bottom > VH() - 80) el.scrollIntoView({ block: 'center', behavior: 'smooth' });
    }
  }
  // 23.12 Юрій: нахил за пальцем на сенсорі й «дихання» виглядали як тремтіння екрана — прибрано.
  // Вибрана картка спокійно більшає й світиться, без руху самої по собі.
  window.__anyplayTvTilt = function () {};
  function center(r) { return { x: r.left + r.width / 2, y: r.top + r.height / 2 }; }
  // вкладки вгорі: вліво-вправо одразу перемикає вкладку (з малою затримкою, щоб не вантажити кожну проміжну)
  var navTimer = 0;
  function navButtons() { return [].slice.call(document.querySelectorAll('#nav button')).filter(visible); }
  function navMove(dir) {
    var l = navButtons(), i = l.indexOf(cur);
    if (i < 0) return false;
    var j = i + (dir === 'right' ? 1 : -1);
    if (j < 0) return true;
    // за останньою вкладкою — баланс і профіль праворуч угорі
    if (j >= l.length) { var w = [].slice.call(document.querySelectorAll('#who button')).filter(visible)[0]; if (w) focusEl(w, true); return true; }
    focusEl(l[j], true);
    try { l[j].scrollIntoView({ block: 'nearest', inline: 'nearest' }); } catch (e) {}
    clearTimeout(navTimer);
    var b = l[j]; navTimer = setTimeout(function () { if (cur === b) b.click(); }, 450);
    return true;
  }
  // з вкладок униз — туди, де був у цій вкладці востаннє, інакше на головну кнопку
  function intoContent() {
    var head = document.getElementById('top');
    var l = items().filter(function (e) { return !(head && head.contains(e)) && e.getBoundingClientRect().top > 0; });
    if (!l.length) return false;
    focusEl(bySig(mem[viewKey()], l) || first(l));
    return true;
  }
  // попередня / наступна вкладка (кнопки L1/R1 на геймпаді, Play/Pause на пульті Apple TV, PageUp/PageDown)
  function tab(dir) {
    var l = navButtons(); if (!l.length) return;
    var on = document.querySelector('#nav button.on'), i = Math.max(0, l.indexOf(on)), j = (i + (dir > 0 ? 1 : -1) + l.length) % l.length;
    clearTimeout(navTimer);
    try { l[j].click(); } catch (e) {}
    hint();
    setTimeout(function () { if (!intoContent()) focusEl(l[j], true); }, 320);
  }
  function move(dir) {
    lastDir = dir;
    var list = items();
    if (!list.length) return false;
    if (cur && (!document.contains(cur) || list.indexOf(cur) < 0)) { var same = bySig(lastSig, list); if (same) focusEl(same, true); }
    if (!cur || !document.contains(cur) || list.indexOf(cur) < 0) { focusEl(bySig(mem[viewKey()], list) || first(list)); return true; }
    if (inNav(cur)) { if (dir === 'left' || dir === 'right') return navMove(dir); if (dir === 'down' && intoContent()) return true; if (dir === 'up') return true; }
    var a = cur.getBoundingClientRect(), ac = center(a), best = null, bs = 1e12;
    for (var i = 0; i < list.length; i++) {
      var el = list[i]; if (el === cur) continue;
      var r = el.getBoundingClientRect(), c = center(r), dx = c.x - ac.x, dy = c.y - ac.y, main, side;
      if (dir === 'left') { if (r.right > a.left + 2 && c.x >= ac.x - 2) continue; main = -dx; side = Math.abs(dy); }
      else if (dir === 'right') { if (r.left < a.right - 2 && c.x <= ac.x + 2) continue; main = dx; side = Math.abs(dy); }
      else if (dir === 'up') { if (r.bottom > a.top + 2 && c.y >= ac.y - 2) continue; main = -dy; side = Math.abs(dx); }
      else { if (r.top < a.bottom - 2 && c.y <= ac.y + 2) continue; main = dy; side = Math.abs(dx); }
      if (main <= 0) continue;
      var score = main + side * 2.2;
      if (score < bs) { bs = score; best = el; }
    }
    // угору зі сторінки — на вкладки (а не на профіль, що теж угорі): вкладки потрібні частіше
    var head = document.getElementById('top');
    if (best && dir === 'up' && head && head.contains(best) && !head.contains(cur)) {
      var on0 = document.querySelector('#nav button.on');
      if (on0 && visible(on0)) best = on0;
    }
    // з профілю вниз — у сторінку, туди, де був
    if (dir === 'down' && head && head.contains(cur) && intoContent()) return true;
    if (best) { focusEl(best); return true; }
    if (dir === 'up' && !inNav(cur) && (document.scrollingElement || document.documentElement).scrollTop < 10) {
      var on = document.querySelector('#nav button.on');
      if (on && visible(on)) { focusEl(on, true); return true; }
    }
    // на краю: прокрутити сторінку, щоб показати решту
    if (dir === 'up' || dir === 'down') { scrollBy({ top: dir === 'up' ? -300 : 300, behavior: 'smooth' }); setTimeout(function () { var l = items(); if (l.length && (!cur || l.indexOf(cur) < 0)) focusEl(l[0], true); }, 350); }
    return false;
  }
  function press() {
    if (!cur || !document.contains(cur)) { move('down'); return; }
    var t = cur.tagName;
    if ((t === 'INPUT' || t === 'TEXTAREA') && textual(cur) && window.__anyplayTvNative && typeof __anyplayTvNative.input === 'function') {
      // Apple TV: у сторінці немає своєї клавіатури — текст вводиться клавіатурою системи (програма поверне його в __anyplayTvSet)
      __anyplayTvNative.input(JSON.stringify({ v: cur.value || '', p: cur.placeholder || cur.getAttribute('aria-label') || '', k: cur.type || 'text', m: t === 'TEXTAREA' }));
      return;
    }
    if (t === 'INPUT' || t === 'TEXTAREA') { cur.focus(); try { cur.click(); } catch (e) {} return; }
    if (t === 'SELECT') { cur.focus(); return; }
    cur.click();
    setTimeout(function () { if (!cur || !document.contains(cur) || !visible(cur)) { cur = null; move('down'); } }, 400);
  }
  function textual(el) { var k = (el.type || 'text').toLowerCase(); return el.tagName === 'TEXTAREA' || ['text', 'search', 'email', 'password', 'tel', 'url', 'number'].indexOf(k) >= 0; }
  // текст від програми (Apple TV): кладемо в поле, як після набору
  window.__anyplayTvSet = function (v) {
    var el = cur; if (!el || !document.contains(el)) return;
    var proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
    try { Object.getOwnPropertyDescriptor(proto, 'value').set.call(el, String(v)); } catch (e) { el.value = String(v); }
    el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true }));
  };
  // повзунок (яскравість тощо): вліво-вправо міняє значення
  function slide(el, dir) {
    var st = +el.step || 1, v = +el.value + (dir === 'right' ? st : -st);
    if (el.min !== '') v = Math.max(+el.min, v); if (el.max !== '') v = Math.min(+el.max, v);
    el.value = v; el.dispatchEvent(new Event('input', { bubbles: true })); el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  function back() {
    try { if (typeof window.__anyplayBack === 'function' && window.__anyplayBack()) return true; } catch (e) {}
    // відкрите вікно: шукаємо кнопку закриття
    var close = [].slice.call(document.querySelectorAll('[data-close],.close,.x,[aria-label="Закрити"],[aria-label="Close"]')).filter(visible)[0];
    if (close) { close.click(); return true; }
    if (window.__anyplayTvApp) return false;   // Apple TV: далі вирішує програма (закрити сторінку)
    if (history.length > 1) { history.back(); return true; }
    try { tizen.application.getCurrentApplication().exit(); } catch (e) {}
    try { if (window.webOS && webOS.platformBack) webOS.platformBack(); } catch (e) {}
    return false;
  }

  // гра відкрита (watch.html): стрілки й OK там керують приставкою через геймпад, тож пульт лише «Назад»
  var playing = /watch\.html/.test(location.pathname);

  // кнопки пульта від самої програми (Apple TV: у сторінці немає подій клавіатури від пульта)
  window.__anyplayTvKey = function (n) {
    if (n === 'back') return back();
    if (playing) return;
    if (n === 'prevTab' || n === 'nextTab') { tab(n === 'nextTab' ? 1 : -1); return; }
    if ((n === 'left' || n === 'right') && cur && cur.tagName === 'INPUT' && cur.type === 'range') { slide(cur, n); return; }
    if (n === 'ok') press(); else move(n);
  };

  document.addEventListener('keydown', function (e) {
    var k = e.keyCode, a = document.activeElement, typing = a && (a.tagName === 'INPUT' || a.tagName === 'TEXTAREA') && a.type !== 'checkbox' && a.type !== 'radio';
    if (is(k, 'back') && !(typing && (k === 8))) { e.preventDefault(); e.stopPropagation(); if (typing) { a.blur(); return; } back(); return; }
    if (playing) return;
    if (typing && (is(k, 'left') || is(k, 'right'))) return;
    if (typing && is(k, 'ok')) { a.blur(); return; }
    var d = is(k, 'left') ? 'left' : is(k, 'right') ? 'right' : is(k, 'up') ? 'up' : is(k, 'down') ? 'down' : '';
    if (d) { e.preventDefault(); e.stopPropagation(); move(d); return; }
    if (is(k, 'ok')) { e.preventDefault(); e.stopPropagation(); press(); return; }
    // PageUp/PageDown, канали +/−, L1/R1 геймпада (Android) — сусідня вкладка
    if (k === 33 || k === 427 || k === 166 || k === 102) { e.preventDefault(); tab(-1); return; }
    if (k === 34 || k === 428 || k === 167 || k === 103) { e.preventDefault(); tab(1); }
  }, true);

  // кнопки пульта Samsung, які інакше забирає телевізор
  try { ['MediaPlayPause', 'ColorF0Red', 'ColorF1Green', 'ColorF2Yellow', 'ColorF3Blue'].forEach(function (n) { tizen.tvinputdevice.registerKey(n); }); } catch (e) {}

  // після зміни екрана (новий вміст) — вибрати першу кнопку, якщо вибрана зникла
  new MutationObserver(function (ms) {
    // свій відблиск (tv-shine) — не зміна екрана
    if (ms.every(function (m) { return [].every.call(m.addedNodes, isShine) && [].every.call(m.removedNodes, isShine); })) return;
    if (cur && (!document.contains(cur) || !visible(cur))) {
      cur.classList.remove('tv-focus'); cur = null;
      // та сама кнопка вже на новому місці: одразу на неї, без анімації
      var same = !playing && bySig(lastSig, items());
      if (same) { focusEl(same, true, true); return; }
    }
    // екран оновився (картки перемальовано): лишаємось на тій самій кнопці, інакше там, де були в цій вкладці
    if (!cur && !playing) { clearTimeout(mo.t); mo.t = setTimeout(function () { if (!cur) { var l = items(); if (l.length) focusEl(bySig(lastSig, l) || bySig(mem[viewKey()], l) || nearest(l) || first(l), true); } }, 200); }
  }).observe(document.documentElement, { childList: true, subtree: true });
  var mo = {};
  function isShine(n) { return n.nodeName === 'TV-SHINE'; }
  // перша вибрана кнопка: «Грати», інакше головна кнопка екрана, інакше перша
  function first(l) {
    var pick = function (sel) { var e = document.querySelector(sel); return e && l.indexOf(e) >= 0 ? e : null; };
    return pick('[data-act="play"]') || pick('.btn.primary') || pick('.btn:not(.ghost)') || l[0];
  }
  // підказка керування: перші кілька запусків і після перемикання вкладки
  var T = function (x) { try { return window.T ? window.T(x) : x; } catch (e) { return x; } };
  function hint() {
    if (playing || !document.querySelector('#nav')) return;
    var n = 0; try { n = +localStorage.getItem('anyplay_tv_hint') || 0; } catch (e) {}
    if (n >= 6) return;
    try { localStorage.setItem('anyplay_tv_hint', String(n + 1)); } catch (e) {}
    var h = document.getElementById('tv-hint');
    if (!h) { h = document.createElement('div'); h.id = 'tv-hint'; document.body.appendChild(h); }
    h.innerHTML = '<b>▲</b> ' + T('вкладки') + '&nbsp;&nbsp;&nbsp;<b>◀ ▶</b> ' + T('перемкнути') + '&nbsp;&nbsp;&nbsp;<b>OK</b> ' + T('вибрати') + '&nbsp;&nbsp;&nbsp;<b>' + T('Назад') + '</b> ' + T('повернутись');
    h.style.opacity = '1';
    clearTimeout(h._t); h._t = setTimeout(function () { h.style.opacity = '0'; }, 5000);
  }
  function start() { if (!playing) { var l = items(); if (l.length) focusEl(first(l), true); hint(); } }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', function () { setTimeout(start, 300); }); else setTimeout(start, 300);
})();
