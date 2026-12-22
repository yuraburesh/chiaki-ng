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

  // стиль: помітна рамка на вибраному елементі, трохи більший масштаб для читання з дивана
  var css = document.createElement('style');
  css.textContent =
    // на великому екрані (1080p у пікселях сторінки) — трохи більше, щоб читалось з дивана; Android TV і так дає 960×540
    (innerWidth >= 1400 ? 'html.anyplay-tv{zoom:1.15}' : '') +
    '.anyplay-tv *{cursor:none!important}' +
    // рамка всередині кнопки (зовнішню обрізали смуги вкладок і картки) і світіння; без збільшення, щоб нічого не наїжджало
    '.anyplay-tv .tv-focus{outline:3px solid #8fe3ff!important;outline-offset:-3px!important;box-shadow:0 0 22px rgba(143,227,255,.55)!important;' +
    'filter:brightness(1.18);transition:box-shadow .12s ease,filter .12s ease;position:relative;z-index:5}' +
    '.anyplay-tv :focus{outline:none}';
  (document.head || document.documentElement).appendChild(css);
  document.documentElement.classList.add('anyplay-tv');

  // що можна вибрати пультом
  var SEL = 'button,a[href],input:not([type=hidden]),select,textarea,[onclick],[role=button],[tabindex]:not([tabindex="-1"]),[data-tv],.btn,.tile,.card,label[for]';
  function visible(el) {
    if (!el || el.disabled) return false;
    var r = el.getBoundingClientRect();
    if (r.width < 6 || r.height < 6) return false;
    if (r.bottom < 0 || r.right < 0 || r.top > innerHeight || r.left > innerWidth) {
      // поза екраном теж можна, якщо сторінка прокручується; але не приховане
    }
    var s = getComputedStyle(el);
    if (s.visibility === 'hidden' || s.display === 'none' || +s.opacity === 0 || s.pointerEvents === 'none') return false;
    // елемент має бути зверху (не під модальним вікном)
    var cx = Math.min(Math.max(r.left + r.width / 2, 1), innerWidth - 1), cy = Math.min(Math.max(r.top + r.height / 2, 1), innerHeight - 1);
    if (r.top >= 0 && r.bottom <= innerHeight) {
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
  var cur = null;
  function focusEl(el, noScroll) {
    if (cur) cur.classList.remove('tv-focus');
    cur = el;
    if (!el) return;
    el.classList.add('tv-focus');
    try { el.focus({ preventScroll: true }); } catch (e) {}
    if (!noScroll) {
      var r = el.getBoundingClientRect();
      if (r.top < 80 || r.bottom > innerHeight - 80) el.scrollIntoView({ block: 'center', behavior: 'smooth' });
    }
  }
  function center(r) { return { x: r.left + r.width / 2, y: r.top + r.height / 2 }; }
  function move(dir) {
    var list = items();
    if (!list.length) return false;
    if (!cur || !document.contains(cur) || list.indexOf(cur) < 0) { focusEl(first(list)); return true; }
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
    if (best) { focusEl(best); return true; }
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
    if (is(k, 'ok')) { e.preventDefault(); e.stopPropagation(); press(); }
  }, true);

  // кнопки пульта Samsung, які інакше забирає телевізор
  try { ['MediaPlayPause', 'ColorF0Red', 'ColorF1Green', 'ColorF2Yellow', 'ColorF3Blue'].forEach(function (n) { tizen.tvinputdevice.registerKey(n); }); } catch (e) {}

  // після зміни екрана (новий вміст) — вибрати першу кнопку, якщо вибрана зникла
  new MutationObserver(function () {
    if (cur && (!document.contains(cur) || !visible(cur))) { cur.classList.remove('tv-focus'); cur = null; }
    if (!cur && !playing) { clearTimeout(mo.t); mo.t = setTimeout(function () { if (!cur) { var l = items(); if (l.length) focusEl(first(l), true); } }, 250); }
  }).observe(document.documentElement, { childList: true, subtree: true });
  var mo = {};
  // перша вибрана кнопка: «Грати», інакше головна кнопка екрана, інакше перша
  function first(l) {
    var pick = function (sel) { var e = document.querySelector(sel); return e && l.indexOf(e) >= 0 ? e : null; };
    return pick('[data-act="play"]') || pick('.btn.primary') || pick('.btn:not(.ghost)') || l[0];
  }
  function start() { if (!playing) { var l = items(); if (l.length) focusEl(first(l), true); } }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', function () { setTimeout(start, 300); }); else setTimeout(start, 300);
})();
