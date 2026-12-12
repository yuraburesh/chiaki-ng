/* AnyPlay 172: керування сайтом gta6map.io з клавіатури й будь-якого джойстика, коли сайт відкритий у програмі AnyPlay
   поверх гри. Сам сайт не змінюємо: усі позначки, іконки, вхід — його. Скрипт лише імітує мишу (курсор, перетягування,
   коліщатко, клац) у сторінці. Лежить на сервері бота (/app/gta6map/control.js), тож правки не потребують нових збірок.
   Програма додає його в сторінку так: <script src="…/control.js?lang=uk&host=desktop">.
   Повідомлення програмі: console.log("anyplay:back") — назад у меню паузи, "anyplay:game" — одразу в гру. */
(function () {
  'use strict';
  if (window.__anyplayCtl) return;
  window.__anyplayCtl = 1;
  var me = document.currentScript && document.currentScript.src ? new URL(document.currentScript.src) : null;
  var LANG = (me && me.searchParams.get('lang')) || 'uk';
  var HOST = (me && me.searchParams.get('host')) || 'desktop';
  var TX = {
    uk: { ls: 'Лівий стік', rs: 'Правий стік', pad: 'Джойстик', keys: 'Клавіатура', cur: 'курсор', pan: 'рухати карту', zoom: 'збільшити, зменшити', click: 'натиснути', back: 'назад у меню',
      menu: 'список категорій', search: 'пошук', help: 'підказка', game: 'у гру', wheel: 'коліщатко або тачпад теж працюють' },
    ru: { ls: 'Левый стик', rs: 'Правый стик', pad: 'Джойстик', keys: 'Клавиатура', cur: 'курсор', pan: 'двигать карту', zoom: 'приблизить, отдалить', click: 'нажать', back: 'назад в меню',
      menu: 'список категорий', search: 'поиск', help: 'подсказка', game: 'в игру', wheel: 'колесо мыши и тачпад тоже работают' },
    pl: { ls: 'Lewa gałka', rs: 'Prawa gałka', pad: 'Pad', keys: 'Klawiatura', cur: 'kursor', pan: 'przesuń mapę', zoom: 'przybliż, oddal', click: 'kliknij', back: 'wróć do menu',
      menu: 'lista kategorii', search: 'szukaj', help: 'pomoc', game: 'do gry', wheel: 'kółko myszy i touchpad też działają' },
    en: { ls: 'Left stick', rs: 'Right stick', pad: 'Gamepad', keys: 'Keyboard', cur: 'cursor', pan: 'move the map', zoom: 'zoom in, out', click: 'click', back: 'back to menu',
      menu: 'category list', search: 'search', help: 'help', game: 'to the game', wheel: 'mouse wheel and touchpad work too' },
    de: { ls: 'Linker Stick', rs: 'Rechter Stick', pad: 'Gamepad', keys: 'Tastatur', cur: 'Cursor', pan: 'Karte bewegen', zoom: 'zoomen', click: 'klicken', back: 'zurück zum Menü',
      menu: 'Kategorienliste', search: 'Suche', help: 'Hilfe', game: 'zum Spiel', wheel: 'Mausrad und Touchpad gehen auch' },
    es: { ls: 'Stick izq.', rs: 'Stick der.', pad: 'Mando', keys: 'Teclado', cur: 'cursor', pan: 'mover el mapa', zoom: 'acercar, alejar', click: 'pulsar', back: 'volver al menú',
      menu: 'lista de categorías', search: 'buscar', help: 'ayuda', game: 'al juego', wheel: 'la rueda y el touchpad también funcionan' },
    pt: { ls: 'Analógico esq.', rs: 'Analógico dir.', pad: 'Controle', keys: 'Teclado', cur: 'cursor', pan: 'mover o mapa', zoom: 'aproximar, afastar', click: 'clicar', back: 'voltar ao menu',
      menu: 'lista de categorias', search: 'buscar', help: 'ajuda', game: 'ao jogo', wheel: 'roda do mouse e touchpad também funcionam' }
  };
  var T = TX[LANG] || TX.en;
  var say = function (m) { try { console.log('anyplay:' + m); } catch (e) {} };

  // ── курсор джойстика ──
  var css = document.createElement('style');
  css.textContent = '#ap-cur{position:fixed;left:0;top:0;width:30px;height:30px;margin:-15px 0 0 -15px;border-radius:50%;border:3px solid #fff;'
    + 'box-shadow:0 0 0 2px #ff4f8b,0 2px 10px #000a;z-index:2147483646;pointer-events:none;display:none;transition:transform .08s}'
    + '#ap-cur:after{content:"";position:absolute;left:50%;top:50%;width:6px;height:6px;margin:-3px;border-radius:50%;background:#ff4f8b}'
    + '#ap-cur.down{transform:scale(.8)}'
    + '#ap-help{position:fixed;left:50%;bottom:16px;transform:translateX(-50%);z-index:2147483645;background:#1b1230f0;color:#f5f3f7;'
    + 'border:1px solid #ffffff40;border-radius:12px;padding:10px 14px;font:500 13px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;'
    + 'box-shadow:0 8px 30px #000a;max-width:min(94vw,760px);transition:opacity .3s;pointer-events:none}'
    + '#ap-help b{display:block;font-size:11.5px;letter-spacing:1.4px;text-transform:uppercase;color:#8fe3ff;margin-bottom:4px}'
    + '#ap-help span{display:inline-block;margin:2px 12px 2px 0;white-space:nowrap}'
    + '#ap-help kbd{display:inline-block;min-width:20px;text-align:center;padding:0 5px;margin-right:4px;border:1px solid #ffffff66;border-bottom-width:2px;'
    + 'border-radius:5px;font:600 11.5px/1.6 system-ui,sans-serif;background:#ffffff14}';
  (document.head || document.documentElement).appendChild(css);
  var cur = document.createElement('div'); cur.id = 'ap-cur';
  var help = document.createElement('div'); help.id = 'ap-help'; help.style.opacity = '0';
  function mount() { if (document.body && !cur.parentNode) { document.body.appendChild(cur); document.body.appendChild(help); } }
  if (document.body) mount(); else document.addEventListener('DOMContentLoaded', mount);

  var cx = innerWidth * 0.6, cy = innerHeight / 2, padOn = false;
  function place() { cur.style.left = cx + 'px'; cur.style.top = cy + 'px'; }
  function showCur(on) { padOn = on; cur.style.display = on ? 'block' : 'none'; place(); }

  // ── імітація миші ──
  function viewport() { return document.querySelector('.ol-viewport') || document.querySelector('canvas'); }
  function onMap(x, y) { var el = document.elementFromPoint(x, y), v = viewport(); return !!(el && v && v.contains(el)); }
  function pe(type, x, y, target, buttons) {
    var o = { bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y, screenX: x, screenY: y, pointerId: 1,
      pointerType: 'mouse', isPrimary: true, button: 0, buttons: buttons, view: window };
    target.dispatchEvent(new PointerEvent(type, o));
    var mt = { pointerdown: 'mousedown', pointermove: 'mousemove', pointerup: 'mouseup' }[type];
    if (mt) target.dispatchEvent(new MouseEvent(mt, o));
  }
  // перетягування карти: одна «рука» на весь рух, щоб карта йшла плавно
  var drag = null;
  function dragBy(dx, dy) {
    var v = viewport(); if (!v) return;
    var t = v.querySelector('canvas') || v;
    if (!drag) {
      var b = v.getBoundingClientRect();
      drag = { x: b.left + b.width / 2, y: b.top + b.height / 2, t: t };
      pe('pointerdown', drag.x, drag.y, t, 1);
    }
    drag.x += dx; drag.y += dy; drag.last = Date.now();
    pe('pointermove', drag.x, drag.y, t, 1);
  }
  function dragEnd() { if (drag) { pe('pointerup', drag.x, drag.y, drag.t, 0); drag = null; } }
  setInterval(function () { if (drag && Date.now() - drag.last > 120) dragEnd(); }, 60);
  function zoom(dir, x, y) {
    var v = viewport(); if (!v) return;
    // кнопки «Приблизить/Отдалить» сайту найнадійніші; біля курсора — коліщатком
    if (x == null) {
      var btn = document.querySelector(dir > 0 ? '[aria-label="Приблизить"],[aria-label="Zoom in"],.ol-zoom-in' : '[aria-label="Отдалить"],[aria-label="Zoom out"],.ol-zoom-out');
      if (btn) { btn.click(); return; }
      var b = v.getBoundingClientRect(); x = b.left + b.width / 2; y = b.top + b.height / 2;
    }
    var t = document.elementFromPoint(x, y) || v;
    t.dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y, deltaY: dir > 0 ? -120 : 120, deltaMode: 0, view: window }));
  }
  function clickAt(x, y) {
    var el = document.elementFromPoint(x, y); if (!el) return;
    cur.classList.add('down'); setTimeout(function () { cur.classList.remove('down'); }, 120);
    if (onMap(x, y)) {
      pe('pointerdown', x, y, el, 1); pe('pointerup', x, y, el, 0);
      el.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, clientX: x, clientY: y, view: window }));
      return;
    }
    var f = el.closest('input,textarea,select,[contenteditable]');
    if (f) { f.focus(); return; }
    (el.closest('button,a,[role=button],label,summary') || el).click();
  }
  function scrollAt(x, y, dy) {
    var el = document.elementFromPoint(x, y);
    while (el && el !== document.body) {
      var s = getComputedStyle(el);
      if (/(auto|scroll)/.test(s.overflowY) && el.scrollHeight > el.clientHeight + 2) { el.scrollBy(0, dy); return true; }
      el = el.parentElement;
    }
    return false;
  }
  function toggleMenu() {
    var b = document.querySelector('aside button[aria-expanded],complementary button[aria-expanded]')
      || [].slice.call(document.querySelectorAll('button')).filter(function (x) { return /меню|menu/i.test(x.getAttribute('aria-label') || x.textContent); })[0];
    if (b) b.click();
  }
  function focusSearch() {
    var s = document.querySelector('input[type=search],input[placeholder*="оиск"],input[placeholder*="earch"]');
    if (s) { s.focus(); s.select && s.select(); }
  }
  function typing() { var a = document.activeElement; return !!(a && (/^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName) || a.isContentEditable)); }
  function escape() {
    var a = document.activeElement;
    if (typing()) { a.blur(); return; }
    var d = document.querySelector('[role=dialog] button[aria-label="Close"],[role=dialog] button[aria-label*="акрыть"],[role=dialog] button[aria-label*="lose"]');
    if (d) { d.click(); return; }
    say('back');
  }

  // ── підказка ──
  var helpT = 0;
  function showHelp(kind, ms) {
    mount();
    var k = function (a, b) { return '<span><kbd>' + a + '</kbd>' + b + '</span>'; };
    help.innerHTML = kind === 'pad'
      ? '<b>' + T.pad + '</b>' + k(T.ls, T.cur) + k(T.rs, T.pan) + k('RT / LT', T.zoom) + k('✕ / A', T.click)
        + k('○ / B', T.back) + k('△ / Y', T.menu) + k('□ / X', T.search) + k('Options', T.game)
      : '<b>' + T.keys + '</b>' + k('W A S D', T.pan) + k('← ↑ → ↓', T.pan) + k('+ / −', T.zoom) + k('M', T.menu) + k('/', T.search)
        + k('Esc', T.back) + k('H', T.help) + '<span>' + T.wheel + '</span>';
    help.style.opacity = '1';
    clearTimeout(helpT); helpT = setTimeout(function () { help.style.opacity = '0'; }, ms || 7000);
  }
  var helpKind = '';
  function hint(kind) { if (helpKind !== kind) { helpKind = kind; showHelp(kind); } }
  setTimeout(function () { hint('keys'); }, 1500);

  // ── клавіатура ──
  var held = {};
  var PAN = { KeyW: [0, -1], ArrowUp: [0, -1], KeyS: [0, 1], ArrowDown: [0, 1], KeyA: [-1, 0], ArrowLeft: [-1, 0], KeyD: [1, 0], ArrowRight: [1, 0] };
  addEventListener('keydown', function (e) {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    if (e.key === 'Escape') { if (typing() || document.querySelector('[role=dialog]')) { escape(); e.preventDefault(); e.stopPropagation(); } return; }
    if (typing()) return;
    if (PAN[e.code]) { held[e.code] = 1; e.preventDefault(); e.stopPropagation(); return; }
    var k = e.key;
    if (k === '+' || k === '=' || e.code === 'NumpadAdd' || e.code === 'KeyE') { zoom(1, padOn ? cx : null, padOn ? cy : null); }
    else if (k === '-' || k === '_' || e.code === 'NumpadSubtract' || e.code === 'KeyQ') { zoom(-1, padOn ? cx : null, padOn ? cy : null); }
    else if (e.code === 'KeyM') toggleMenu();
    else if (k === '/' || e.code === 'KeyF') focusSearch();
    else if (e.code === 'KeyH') showHelp('keys', 12000);
    else return;
    hint('keys'); e.preventDefault(); e.stopPropagation();
  }, true);
  addEventListener('keyup', function (e) { delete held[e.code]; }, true);
  addEventListener('blur', function () { held = {}; dragEnd(); });
  addEventListener('mousemove', function (e) { if (padOn && e.isTrusted) showCur(false); }, true);

  // ── джойстик (Gamepad API: Xbox, DualSense, DualShock, Switch Pro та інші зі стандартною розкладкою) ──
  var prev = [], rep = {}, last = performance.now();
  function pressed(gp, i) { var b = gp.buttons[i]; return !!b && (b.pressed || b.value > 0.5); }
  function dz(v) { return Math.abs(v) < 0.18 ? 0 : (v - Math.sign(v) * 0.18) / 0.82; }
  function tick(now) {
    var dt = Math.min(0.05, (now - last) / 1000); last = now;
    // клавіші, що тримають: плавний рух карти
    var kx = 0, ky = 0;
    for (var c in held) { kx += PAN[c][0]; ky += PAN[c][1]; }
    if (kx || ky) dragBy(-kx * 900 * dt, -ky * 900 * dt);
    var pads = navigator.getGamepads ? navigator.getGamepads() : [];
    for (var p = 0; p < pads.length; p++) {
      var gp = pads[p]; if (!gp || !gp.connected) continue;
      var pr = prev[p] || []; var now2 = [];
      for (var i = 0; i < gp.buttons.length; i++) now2[i] = pressed(gp, i);
      var down = function (i) { return now2[i] && !pr[i]; };
      var lx = dz(gp.axes[0] || 0), ly = dz(gp.axes[1] || 0), rx = dz(gp.axes[2] || 0), ry = dz(gp.axes[3] || 0);
      var any = lx || ly || rx || ry || now2.some(Boolean);
      if (any) { if (!padOn) showCur(true); hint('pad'); }
      // лівий стік — курсор; біля краю карти карта їде сама
      if (lx || ly) {
        var sp = 1100 * dt;
        cx = Math.max(4, Math.min(innerWidth - 4, cx + lx * Math.abs(lx) * sp * 1.6));
        cy = Math.max(4, Math.min(innerHeight - 4, cy + ly * Math.abs(ly) * sp * 1.6));
        place();
        if (onMap(cx, cy)) {
          var ex = cx < 40 ? -1 : cx > innerWidth - 40 ? 1 : 0, ey = cy < 40 ? -1 : cy > innerHeight - 40 ? 1 : 0;
          if (ex || ey) dragBy(-ex * 700 * dt, -ey * 700 * dt);
        }
      }
      // правий стік або хрестовина — рух карти (над списком — прокрутка списку)
      var px = rx + (now2[15] ? 1 : 0) - (now2[14] ? 1 : 0), py = ry + (now2[13] ? 1 : 0) - (now2[12] ? 1 : 0);
      if (px || py) {
        if (padOn && !onMap(cx, cy) && py && scrollAt(cx, cy, py * 900 * dt)) {}
        else dragBy(-px * 1000 * dt, -py * 1000 * dt);
      }
      // курки й бамперы — збільшення біля курсора (повтор, поки тримаєш)
      [[7, 1], [5, 1], [6, -1], [4, -1]].forEach(function (z) {
        var key = p + ':' + z[0];
        if (now2[z[0]]) { if (!rep[key] || now - rep[key] > 220) { rep[key] = now; zoom(z[1], cx, cy); } }
        else delete rep[key];
      });
      if (down(0)) clickAt(cx, cy);
      if (down(1)) escape();
      if (down(3)) toggleMenu();
      if (down(2)) focusSearch();
      if (down(9)) say('game');
      if (down(8)) showHelp('pad', 12000);
      prev[p] = now2;
    }
    requestAnimationFrame(tick);
  }
  requestAnimationFrame(tick);
  addEventListener('gamepadconnected', function () { showCur(true); showHelp('pad', 9000); helpKind = 'pad'; });
  say('ready:' + HOST);
})();
