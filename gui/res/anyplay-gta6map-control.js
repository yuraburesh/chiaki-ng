/* AnyPlay 172: керування сайтом gta6map.io з клавіатури й будь-якого джойстика, коли сайт відкритий у програмі AnyPlay
   поверх гри. Сам сайт не змінюємо: усі позначки, іконки, вхід — його. Скрипт лише імітує мишу (курсор, перетягування,
   коліщатко, клац) у сторінці. Лежить на сервері бота (/app/gta6map/control.js), тож правки не потребують нових збірок.
   Програма на комп'ютері вставляє текст скрипта (на початку var __apLang, __apServer); Android і iPhone вставляють
   <script src="…/control.js?lang=uk&host=mobile&api=…"> у рамку, якій сторінка меню дала ім'я anyplay|мова|сервер.
   Повідомлення програмі: console.log("anyplay:back") — назад у меню паузи, "anyplay:game" — одразу в гру.
   191: джойстик як на карті в самій GTA (приціл посередині, ✕ — місце і «Знайдено»); програма на комп'ютері передає
   стан джойстика сама (window.__anyplayPad), бо вбудований браузер Qt джойстика не бачить.
   191 «Маршрут у грі»: коли програма задала var __apRoute, у картці місця є кнопка (і □ на джойстику) — console.log
   "anyplay:route:{x,y,n}", і програма сама ставить мітку на карті в грі. */
(function () {
  'use strict';
  // лише на самій карті: на сторінках входу (Google тощо) нічого не чіпаємо, інакше вхід ламається
  if (!/(^|\.)gta6map\.io$/i.test(location.hostname)) return;
  if (window.__anyplayCtl) return;
  window.__anyplayCtl = 1;
  var me = document.currentScript && document.currentScript.src ? new URL(document.currentScript.src) : null;
  var LANG = (me && me.searchParams.get('lang')) || window.__apLang || 'uk';
  var HOST = (me && me.searchParams.get('host')) || 'desktop';
  var TX = {
    uk: { rt: 'Маршрут у грі', rtGo: 'Ставлю мітку в грі…', sq: 'пошук, у картці: маршрут у грі', mk: 'відкрити місце, ще раз: «Знайдено»', fOn: 'Позначено як знайдене', fOff: 'Позначку «Знайдено» знято', ls: 'Лівий стік', rs: 'Правий стік', pad: 'Джойстик', keys: 'Клавіатура', cur: 'курсор', pan: 'рухати карту', zoom: 'збільшити, зменшити', click: 'натиснути', back: 'назад у меню',
      menu: 'список категорій', search: 'пошук', help: 'підказка', game: 'у гру', wheel: 'коліщатко або тачпад теж працюють',
      lang: 'мова сайту', auto: 'автопереклад', orig: 'Показати оригінал без перекладу', trn: 'Перекладати автоматично', langT: 'Мова сайту', hb: 'Підказки', close: 'Закрити', tp: 'Тачпад', pinch: 'щипок або коліщатко: зум', dpad: 'Хрестовина', helpT: 'показати або сховати підказки', hl: 'ці підказки' },
    ru: { rt: 'Маршрут в игре', rtGo: 'Ставлю метку в игре…', sq: 'поиск, в карточке: маршрут в игре', mk: 'открыть место, ещё раз: «Найдено»', fOn: 'Отмечено как найденное', fOff: 'Отметка «Найдено» снята', ls: 'Левый стик', rs: 'Правый стик', pad: 'Джойстик', keys: 'Клавиатура', cur: 'курсор', pan: 'двигать карту', zoom: 'приблизить, отдалить', click: 'нажать', back: 'назад в меню',
      menu: 'список категорий', search: 'поиск', help: 'подсказка', game: 'в игру', wheel: 'колесо мыши и тачпад тоже работают',
      lang: 'язык сайта', auto: 'автоперевод', orig: 'Показать оригинал без перевода', trn: 'Переводить автоматически', langT: 'Язык сайта', hb: 'Подсказки', close: 'Закрыть', tp: 'Тачпад', pinch: 'щипок или колесо: зум', dpad: 'Крестовина', helpT: 'показать или скрыть подсказки', hl: 'эти подсказки' },
    pl: { rt: 'Trasa w grze', rtGo: 'Ustawiam znacznik w grze…', sq: 'szukaj, w karcie: trasa w grze', mk: 'otwórz miejsce, jeszcze raz: znalezione', fOn: 'Oznaczono jako znalezione', fOff: 'Usunięto oznaczenie', ls: 'Lewa gałka', rs: 'Prawa gałka', pad: 'Pad', keys: 'Klawiatura', cur: 'kursor', pan: 'przesuń mapę', zoom: 'przybliż, oddal', click: 'kliknij', back: 'wróć do menu',
      menu: 'lista kategorii', search: 'szukaj', help: 'pomoc', game: 'do gry', wheel: 'kółko myszy i touchpad też działają',
      lang: 'język strony', auto: 'tłumaczenie automatyczne', orig: 'Pokaż oryginał bez tłumaczenia', trn: 'Tłumacz automatycznie', langT: 'Język strony', hb: 'Podpowiedzi', close: 'Zamknij', tp: 'Touchpad', pinch: 'szczypanie lub kółko: zoom', dpad: 'Krzyżak', helpT: 'pokaż lub ukryj podpowiedzi', hl: 'te podpowiedzi' },
    en: { rt: 'Route in game', rtGo: 'Setting the waypoint in the game…', sq: 'search, in a card: route in game', mk: 'open place, again: mark found', fOn: 'Marked as found', fOff: 'Found mark removed', ls: 'Left stick', rs: 'Right stick', pad: 'Gamepad', keys: 'Keyboard', cur: 'cursor', pan: 'move the map', zoom: 'zoom in, out', click: 'click', back: 'back to menu',
      menu: 'category list', search: 'search', help: 'help', game: 'to the game', wheel: 'mouse wheel and touchpad work too',
      lang: 'site language', auto: 'auto-translated', orig: 'Show the original', trn: 'Translate automatically', langT: 'Site language', hb: 'Hints', close: 'Close', tp: 'Touchpad', pinch: 'pinch or wheel: zoom', dpad: 'D-pad', helpT: 'show or hide hints', hl: 'these hints' },
    de: { rt: 'Route im Spiel', rtGo: 'Setze den Wegpunkt im Spiel…', sq: 'Suche, in der Karte: Route im Spiel', mk: 'Ort öffnen, nochmal: gefunden', fOn: 'Als gefunden markiert', fOff: 'Markierung entfernt', ls: 'Linker Stick', rs: 'Rechter Stick', pad: 'Gamepad', keys: 'Tastatur', cur: 'Cursor', pan: 'Karte bewegen', zoom: 'zoomen', click: 'klicken', back: 'zurück zum Menü',
      menu: 'Kategorienliste', search: 'Suche', help: 'Hilfe', game: 'zum Spiel', wheel: 'Mausrad und Touchpad gehen auch',
      lang: 'Sprache der Seite', auto: 'automatisch übersetzt', orig: 'Original anzeigen', trn: 'Automatisch übersetzen', langT: 'Sprache der Seite', hb: 'Hilfe', close: 'Schließen', tp: 'Touchpad', pinch: 'Zwei Finger oder Rad: Zoom', dpad: 'Steuerkreuz', helpT: 'Hilfe zeigen oder ausblenden', hl: 'diese Hilfe' },
    es: { rt: 'Ruta en el juego', rtGo: 'Poniendo el punto en el juego…', sq: 'buscar, en la ficha: ruta en el juego', mk: 'abrir lugar, otra vez: encontrado', fOn: 'Marcado como encontrado', fOff: 'Marca quitada', ls: 'Stick izq.', rs: 'Stick der.', pad: 'Mando', keys: 'Teclado', cur: 'cursor', pan: 'mover el mapa', zoom: 'acercar, alejar', click: 'pulsar', back: 'volver al menú',
      menu: 'lista de categorías', search: 'buscar', help: 'ayuda', game: 'al juego', wheel: 'la rueda y el touchpad también funcionan',
      lang: 'idioma del sitio', auto: 'traducción automática', orig: 'Mostrar el original', trn: 'Traducir automáticamente', langT: 'Idioma del sitio', hb: 'Ayuda', close: 'Cerrar', tp: 'Touchpad', pinch: 'pellizco o rueda: zoom', dpad: 'Cruceta', helpT: 'mostrar u ocultar la ayuda', hl: 'esta ayuda' },
    pt: { rt: 'Rota no jogo', rtGo: 'Marcando o ponto no jogo…', sq: 'buscar, no cartão: rota no jogo', mk: 'abrir local, de novo: encontrado', fOn: 'Marcado como encontrado', fOff: 'Marcação removida', ls: 'Analógico esq.', rs: 'Analógico dir.', pad: 'Controle', keys: 'Teclado', cur: 'cursor', pan: 'mover o mapa', zoom: 'aproximar, afastar', click: 'clicar', back: 'voltar ao menu',
      menu: 'lista de categorias', search: 'buscar', help: 'ajuda', game: 'ao jogo', wheel: 'roda do mouse e touchpad também funcionam',
      lang: 'idioma do site', auto: 'tradução automática', orig: 'Mostrar o original', trn: 'Traduzir automaticamente', langT: 'Idioma do site', hb: 'Dicas', close: 'Fechar', tp: 'Touchpad', pinch: 'pinça ou roda: zoom', dpad: 'Direcional', helpT: 'mostrar ou ocultar dicas', hl: 'estas dicas' }
  };
  var T = TX[LANG] || TX.en;
  var say = function (m) {   // програмі на комп'ютері — через консоль; на телефоні сайт у рамці сторінки меню — повідомленням
    try { console.log('anyplay:' + m); } catch (e) {}
    try { if (HOST === 'mobile' && parent !== window) parent.postMessage({ anyplayMap: m }, '*'); } catch (e) {}
  };

  function lsGet(k) { try { return JSON.parse(localStorage.getItem(k)); } catch (e) { return null; } }
  function lsSet(k, v) { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, JSON.stringify(v)); } catch (e) {} }

  // ── 195: реклама сайту (Google AdSense: на весь екран між сторінками, смуга внизу, збоку) ──
  // Програми (ПК з 195, Android, iPhone) не завантажують її зовсім; тут запасний варіант для старіших збірок:
  // рекламу ховаємо й прибираємо, щойно вона з'являється, і знімаємо блокування прокрутки, яке вона ставить.
  var AD_SEL = 'ins.adsbygoogle,.adsbygoogle,.google-auto-placed,iframe[id^="aswift_"],iframe[id^="google_ads_iframe"],'
    + 'iframe[src*="googlesyndication.com"],iframe[src*="doubleclick.net"],div[id^="google_ads_"],[id^="google_vignette"],'
    + '[data-vignette-loaded],[data-anchor-status],[data-side-rail-status]';
  var adCss = document.createElement('style');
  adCss.textContent = AD_SEL + '{display:none!important;visibility:hidden!important;width:0!important;height:0!important}';
  (document.head || document.documentElement).appendChild(adCss);
  function adsAway() {
    var n = 0;
    try {
      document.querySelectorAll(AD_SEL).forEach(function (e) { e.remove(); n++; });
      if (/google_vignette/.test(location.hash)) history.replaceState(history.state, '', location.pathname + location.search);
      if (n) [document.documentElement, document.body].forEach(function (e) {   // смуга внизу додає відступ сторінці
        if (e && e.style) { e.style.removeProperty('padding-bottom'); e.style.removeProperty('padding-top'); if (e.style.overflow === 'hidden') e.style.removeProperty('overflow'); }
      });
    } catch (e) {}
  }
  adsAway();
  var adsT = 0;   // не частіше ніж раз на 150 мс: сторінка карти змінюється дуже часто
  try { new MutationObserver(function () { if (!adsT) adsT = setTimeout(function () { adsT = 0; adsAway(); }, 150); }).observe(document.documentElement, { childList: true, subtree: true }); } catch (e) {}
  addEventListener('hashchange', adsAway);

  // ── курсор джойстика ──
  var css = document.createElement('style');
  css.textContent = '#ap-cur{position:fixed;left:0;top:0;width:30px;height:30px;margin:-15px 0 0 -15px;border-radius:50%;border:3px solid #fff;'
    + 'box-shadow:0 0 0 2px #ff4f8b,0 2px 10px #000a;z-index:2147483646;pointer-events:none;display:none;transition:transform .08s}'
    + '#ap-cur:after{content:"";position:absolute;left:50%;top:50%;width:6px;height:6px;margin:-3px;border-radius:50%;background:#ff4f8b}'
    + '#ap-cur.down{transform:scale(.8)}'
    // 191: приціл посередині карти, як на карті в самій GTA; рожевий, коли під ним є місце (✕ відкриє його)
    + '#ap-cur.x{width:44px;height:44px;margin:-22px 0 0 -22px;border:2px solid currentColor;color:#fff;box-shadow:0 0 0 1px #0009,inset 0 0 0 1px #0009,0 0 14px #0008;'
    + 'background:radial-gradient(circle,currentColor 0 2.5px,#0009 3px 4px,transparent 4.5px)}'
    + '#ap-cur.x:after{width:64px;height:64px;margin:-32px;border-radius:0;background:linear-gradient(currentColor,currentColor) 50% 0/2px 11px no-repeat,'
    + 'linear-gradient(currentColor,currentColor) 50% 100%/2px 11px no-repeat,linear-gradient(currentColor,currentColor) 0 50%/11px 2px no-repeat,'
    + 'linear-gradient(currentColor,currentColor) 100% 50%/11px 2px no-repeat;filter:drop-shadow(0 0 1px #000)}'
    + '#ap-cur.x.dim{opacity:.3}'
    + '#ap-cur.x.hot{color:#ff4f8b;box-shadow:0 0 0 1px #0009,inset 0 0 0 1px #0009,0 0 18px #ff4f8b}'
    + '#ap-toast{position:fixed;left:0;top:0;transform:translate(-50%,0);z-index:2147483646;pointer-events:none;padding:8px 14px;border-radius:10px;'
    + 'background:#1b1230f2;color:#f5f3f7;border:1px solid #ffffff40;font:600 14px/1.2 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;white-space:nowrap;'
    + 'box-shadow:0 6px 20px #000a;opacity:0;transition:opacity .2s}#ap-toast.on{opacity:1}#ap-toast.ok{border-color:#2e9d5b;color:#7ee2a3}'
    + '.ap-foc{outline:3px solid #8fe3ff!important;outline-offset:2px}'
    + '.ap-route{display:flex;align-items:center;justify-content:center;gap:8px;width:100%;margin-top:10px;padding:9px 12px;border-radius:10px;'
    + 'border:1px solid #ff4f8b;background:#ff4f8b22;color:#fff;font:600 14px/1.2 system-ui,sans-serif;cursor:pointer}'
    + '.ap-route:hover{background:#ff4f8b44}.ap-route kbd{font:600 12px/1 system-ui,sans-serif;padding:3px 6px;border-radius:5px;background:#fff;color:#111}'
    + '#ap-help{position:fixed;left:50%;bottom:72px;transform:translateX(-50%);z-index:2147483645;background:#1b1230f2;color:#f5f3f7;'
    + 'border:1px solid #ffffff40;border-radius:14px;padding:14px 18px 16px;font:500 13px/1.35 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;'
    + 'box-shadow:0 8px 30px #000a;width:min(94vw,760px);box-sizing:border-box;transition:opacity .25s;opacity:0;pointer-events:none}'
    + '#ap-help.on{opacity:1;pointer-events:auto}'
    + '#ap-help .hd{display:grid;grid-template-columns:32px 1fr 32px;align-items:center;margin-bottom:12px}'
    + '#ap-help .hd b{grid-column:2;text-align:center;font-size:12px;letter-spacing:1.6px;text-transform:uppercase;color:#8fe3ff}'
    + '#ap-help .hd button{grid-column:3;width:32px;height:32px;border-radius:8px;border:1px solid #ffffff33;background:#ffffff10;color:#f5f3f7;font:600 16px/1 system-ui,sans-serif;cursor:pointer;padding:0}'
    + '#ap-help .hd button:hover{border-color:#8fe3ff}'
    + '#ap-help .gr{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));column-gap:28px;row-gap:8px}'
    + '#ap-help .it{display:grid;grid-template-columns:140px minmax(0,1fr);align-items:center;column-gap:12px;min-height:28px}'
    + '#ap-help .ks{display:flex;justify-content:center;align-items:center;gap:6px}'
    + '#ap-help kbd{display:inline-flex;align-items:center;justify-content:center;min-width:28px;height:24px;box-sizing:border-box;padding:0 7px;border:1px solid #ffffff66;border-bottom-width:2px;'
    + 'border-radius:6px;font:600 12px/1 system-ui,sans-serif;background:#ffffff14;white-space:nowrap}'
    + '#ap-hbtn{display:flex;align-items:center;justify-content:center;gap:6px;height:36px;padding:0 12px;box-sizing:border-box;border-radius:10px;border:1px solid #ffffff33;'
    + 'background:#1b1230e6;color:#f5f3f7;font:600 13px/1 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;cursor:pointer;box-shadow:0 4px 16px #0006}'
    + '#ap-hbtn kbd{display:inline-flex;align-items:center;justify-content:center;min-width:20px;height:20px;box-sizing:border-box;padding:0 5px;border:1px solid #ffffff66;border-bottom-width:2px;border-radius:5px;font:600 11px/1 system-ui,sans-serif;background:#ffffff14}'
    + '#ap-hbtn:hover,#ap-hbtn:focus-visible,#ap-hbtn.on{border-color:#8fe3ff;outline:none}'
    + '#ap-bar{position:fixed;top:12px;right:64px;z-index:2147483644;display:flex;gap:8px;align-items:center}';
  (document.head || document.documentElement).appendChild(css);
  var cur = document.createElement('div'); cur.id = 'ap-cur';
  var help = document.createElement('div'); help.id = 'ap-help';
  var toast = document.createElement('div'); toast.id = 'ap-toast';
  function mount() { if (document.body && !cur.parentNode) { document.body.appendChild(cur); document.body.appendChild(help); document.body.appendChild(toast); } }
  if (document.body) mount(); else document.addEventListener('DOMContentLoaded', mount);

  var cx = innerWidth * 0.6, cy = innerHeight / 2, padOn = false;
  function place() { cur.style.left = cx + 'px'; cur.style.top = cy + 'px'; }
  function showCur(on) { padOn = on; cur.style.display = on ? 'block' : 'none'; if (!on) cur.classList.remove('x', 'hot'); place(); }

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
  // 176: сама карта сайту (OpenLayers). Знаходимо її через React і керуємо нею напряму: рух і зум без імітації миші.
  // Головне гальмо було в сайті: під час руху він заново малює всі 5000+ позначок у кожному кадрі (updateWhileInteracting).
  // Вимикаємо це: під час руху позначки їдуть готовою картинкою, перемальовуються, коли рух зупинився (у 50 разів менше роботи).
  var olMap = null, olTries = 0;
  function findMap() {
    var el = viewport();
    while (el) {
      var fk = Object.keys(el).find(function (k) { return k.indexOf('__reactFiber$') === 0; });
      for (var f = fk ? el[fk] : null, n = 0; f && n < 80; f = f.return, n++) {
        for (var st = f.memoizedState, m = 0; st && m < 50; st = st.next, m++) {
          var c = [st.memoizedState, st.memoizedState && st.memoizedState.current];
          for (var i = 0; i < 2; i++) if (c[i] && typeof c[i].getView === 'function' && typeof c[i].getLayers === 'function') return c[i];
        }
      }
      el = el.parentElement;
    }
    return null;
  }
  function tune(map) {
    try {
      (map.getAllLayers ? map.getAllLayers() : map.getLayers().getArray()).forEach(function (l) {
        if (l.updateWhileInteracting_) l.updateWhileInteracting_ = false;
        if (l.updateWhileAnimating_) l.updateWhileAnimating_ = false;
      });
    } catch (e) {}
  }
  function getMap() {
    if (olMap && olMap.getTargetElement && olMap.getTargetElement() && olMap.getTargetElement().isConnected) return olMap;
    olMap = null;
    if (olTries > 400) return null;
    olTries++;
    try { olMap = findMap(); } catch (e) { olMap = null; }
    if (olMap) {
      olTries = 0; tune(olMap);
      try { olMap.getLayers().on('add', function () { tune(olMap); }); } catch (e) {}
    }
    return olMap;
  }
  var mapT = setInterval(function () { if (getMap()) clearInterval(mapT); }, 500);
  // рух і зум «жестом»: поки рух іде, карта в режимі взаємодії (позначки не перемальовуються)
  var act = null;
  function actBegin(map) {
    var v = map.getView();
    if (!act) { act = { v: v }; try { v.beginInteraction(); } catch (e) {} }
    act.last = Date.now();
    return v;
  }
  setInterval(function () {
    if (act && Date.now() - act.last > 160) { var v = act.v; act = null; try { v.endInteraction(); } catch (e) {} }
  }, 50);
  function pixelOf(map, x, y) { var b = map.getViewport().getBoundingClientRect(); return [x - b.left, y - b.top]; }

  // запасний шлях, якщо карту не знайшли: перетягування мишею, одна «рука» на весь рух
  var drag = null;
  function dragBy(dx, dy) {
    var map = getMap();
    if (map) {
      var view = actBegin(map), c = view.getCenter(), r = view.getResolution(), rot = view.getRotation() || 0;
      if (c && r) {
        var cos = Math.cos(rot), sin = Math.sin(rot);
        view.setCenter([c[0] - (dx * cos + dy * sin) * r, c[1] + (dy * cos - dx * sin) * r]);
      }
      return;
    }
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
    var map = getMap();
    if (map) {   // плавний зум на один крок біля курсора (або центру)
      var view = map.getView(), z = view.getZoom();
      if (z == null) return;
      var o = { zoom: Math.round(z) + dir, duration: 220 };
      if (x != null) o.anchor = map.getCoordinateFromPixel(pixelOf(map, x, y));
      try { view.cancelAnimations(); } catch (e) {}
      view.animate(o);
      return;
    }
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
  // щипок двома пальцями на тачпаді (програма передає його сюди): f > 1 — пальці розходяться, карта наближається
  // біля пальців рівно настільки, наскільки розійшлися пальці (як на телефоні)
  var PINCH_GAIN = 1.8;   // тачпад дає малий масштаб жесту; підсилюємо, щоб карта йшла за пальцями, як на телефоні
  window.__anyplayPinch = function (f, x, y) {
    if (!(f > 0) || f === 1) return;
    var map = getMap();
    if (map) f = Math.pow(f, PINCH_GAIN);
    if (map) {
      var view = actBegin(map);
      try { view.cancelAnimations(); } catch (e) {}
      view.adjustResolution(1 / f, map.getCoordinateFromPixel(pixelOf(map, x, y)));
      return;
    }
    var t = document.elementFromPoint(x, y) || viewport(); if (!t) return;
    t.dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y,
      deltaY: -Math.log(f) / Math.LN2 * 300, deltaMode: 0, ctrlKey: true, view: window }));
  };
  // щипок на тачпаді, який браузер сам передає як колесо з Ctrl: той самий плавний зум біля пальців
  addEventListener('wheel', function (e) {
    if (!e.ctrlKey || !e.isTrusted || !getMap() || !onMap(e.clientX, e.clientY)) return;
    e.preventDefault(); e.stopImmediatePropagation();
    var d = e.deltaMode === 1 ? e.deltaY * 16 : e.deltaY;
    window.__anyplayPinch(Math.exp(-d / 100), e.clientX, e.clientY);
  }, { capture: true, passive: false });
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
    var pc = popup() && document.querySelector('.leonida-popup-close');   // картка місця на карті
    if (pc) { pc.click(); return; }
    say('back');
  }

  // ── підказка ──
  // 177: підказки рівною сіткою (дві однакові колонки, клавіші в однаковій колонці по центру); не зникають самі,
  // закриваються хрестиком, клавішею H або Esc; знову відкриваються кнопкою «Підказки» вгорі праворуч або клавішею H
  var helpOn = false, helpKind = '';
  function showHelp(kind) {
    mount();
    helpKind = kind;
    var it = function (keys, label) {
      return '<div class="it"><span class="ks">' + keys.map(function (x) { return '<kbd>' + x + '</kbd>'; }).join('') + '</span><span>' + label + '</span></div>';
    };
    var rows = kind === 'pad'
      ? [it([T.ls], T.pan), it([T.dpad], T.pan), it(['R2', 'L2'], T.zoom), it(['✕'], T.mk), it([T.rs], T.cur),
         it(['○'], T.back), it(['△'], T.menu), it(['□'], window.__apRoute ? T.sq : T.search), it(['Options'], T.game), it(['Share'], T.lang)]
      : [it(['W A S D', '← ↑ → ↓'], T.pan), it(['+', '−'], T.zoom), it(['M'], T.menu), it(['/', 'F'], T.search),
         it(['L'], T.lang), it(['H'], T.hl), it(['Esc'], T.back), it([T.tp], T.pinch)];
    help.innerHTML = '<div class="hd"><b>' + (kind === 'pad' ? T.pad : T.keys) + '</b><button type="button" title="' + T.close + '">✕</button></div>'
      + '<div class="gr">' + rows.join('') + '</div>';
    help.querySelector('.hd button').addEventListener('click', function (e) { e.stopPropagation(); hideHelp(); });
    help.classList.add('on'); helpOn = true; hbtn.classList.add('on');
  }
  function hideHelp() { help.classList.remove('on'); helpOn = false; hbtn.classList.remove('on'); lsSet('anyplay-help-closed', 1); }
  function toggleHelp(kind) { if (helpOn && helpKind === kind) hideHelp(); else showHelp(kind); }
  // перша зміна керування (клавіатура → джойстик): показати підказки для нього один раз
  function hint(kind) { if (helpOn && helpKind !== kind) showHelp(kind); else if (!helpOn && kind === 'pad' && helpKind !== 'pad' && !lsGet('anyplay-help-pad')) { lsSet('anyplay-help-pad', 1); showHelp('pad'); } }
  var hbtn = document.createElement('button'); hbtn.id = 'ap-hbtn'; hbtn.type = 'button';
  hbtn.innerHTML = '<kbd>H</kbd>' + T.hb; hbtn.title = T.helpT + ' (H)';
  hbtn.addEventListener('click', function (e) { e.stopPropagation(); toggleHelp(padOn ? 'pad' : 'keys'); hbtn.blur(); });
  var bar = document.createElement('div'); bar.id = 'ap-bar';
  // на комп'ютері підказки відкриваються самі, поки клієнт їх жодного разу не закрив
  if (HOST === 'desktop' && !lsGet('anyplay-help-closed')) setTimeout(function () { if (!helpOn) showHelp(padOn ? 'pad' : 'keys'); }, 1200);


  // ── мова сайту ──
  // Сайт має свої мови (адреса /ru, /pl…; англійська без префікса). Мови, якої на сайті немає (українська),
  // показуємо так: сайт відкривається мовою-джерелом, а тексти на сторінці підміняються перекладом зі словника
  // сервера AnyPlay (власник править його в CRM: Ще → Система). Сервер недоступний — перекладаємо самі (Google).
  // Вибір клієнта (наша кнопка мови або перемикач мови самого сайту) запам'ятовується, поки мова програми та сама.
  var SITE = { en: 'English', ru: 'Русский', pl: 'Polski', de: 'Deutsch', es: 'Español', pt: 'Português', fr: 'Français',
    it: 'Italiano', ja: '日本語', ko: '한국어', 'zh-CN': '简体中文', 'zh-TW': '繁體中文' };
  var AUTO = { uk: ['Українська', 'ru'] };   // мова: [назва, мова сайту, з якої перекладаємо]
  var SERVER = String((me && me.searchParams.get('api')) || window.__apServer || 'https://34-123-25-16.sslip.io').replace(/\/+$/, '');
    var pref = lsGet('anyplay-lang');
  var want = pref && pref.app === LANG && (SITE[pref.lang] || AUTO[pref.lang]) ? pref.lang : LANG;
  if (!SITE[want] && !AUTO[want]) want = 'en';
  function siteFor(l) { return SITE[l] ? l : AUTO[l][1]; }
  function pageLang() {
    var h = String(document.documentElement.lang || 'en').toLowerCase();
    for (var c in SITE) if (c.toLowerCase() === h) return c;
    return SITE[h.split('-')[0]] ? h.split('-')[0] : 'en';
  }
  function pathFor(code) {
    var parts = location.pathname.split('/');
    for (var c in SITE) if (parts[1] && parts[1].toLowerCase() === c.toLowerCase()) { parts.splice(1, 1); break; }
    var rest = parts.join('/').replace(/^\/+/, '');
    return (code === 'en' ? '/' : '/' + code + (rest ? '/' : '')) + rest + location.search + location.hash;
  }
  function langChoose(l) {
    lsSet('anyplay-lang', { app: LANG, lang: l });
    if (AUTO[l]) lsSet('anyplay-tr-off', null);
    var to = pathFor(siteFor(l));
    if (to === location.pathname + location.search + location.hash) location.reload(); else location.href = to;
  }
  // мова сторінки не та, що треба (перший запуск, інша мова програми) — переходимо один раз
  var redirect = false;
  if (pageLang() !== siteFor(want)) {
    var lastR = +sessionStorage.getItem('anyplay-redir') || 0;
    if (Date.now() - lastR > 15000) { sessionStorage.setItem('anyplay-redir', String(Date.now())); redirect = true; location.replace(pathFor(siteFor(want))); }
  }
  // клієнт перемкнув мову перемикачем самого сайту — запам'ятовуємо
  new MutationObserver(function () {
    var pl = pageLang();
    if (pl !== siteFor(want)) { want = pl; lsSet('anyplay-lang', { app: LANG, lang: pl }); trStop(); langBtn(); }
  }).observe(document.documentElement, { attributes: true, attributeFilter: ['lang'] });

  // кнопка й меню мови
  css.textContent += '#ap-lang{display:flex;box-sizing:border-box;align-items:center;gap:6px;height:36px;padding:0 12px;'
    + 'border-radius:10px;border:1px solid #ffffff33;background:#1b1230e6;color:#f5f3f7;font:600 13px/1 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;'
    + 'cursor:pointer;box-shadow:0 4px 16px #0006}#ap-lang:hover,#ap-lang:focus-visible{border-color:#8fe3ff;outline:none}#ap-lang small{font-weight:500;opacity:.7}'
    + '#ap-lmenu{position:fixed;top:54px;right:64px;z-index:2147483645;min-width:250px;max-height:calc(100vh - 70px);overflow:auto;padding:6px;border-radius:12px;'
    + 'background:#1b1230f5;border:1px solid #ffffff33;box-shadow:0 12px 40px #000b;font:500 14px/1.3 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;color:#f5f3f7}'
    + '#ap-lmenu b{display:block;padding:8px 10px 6px;font-size:11.5px;letter-spacing:1.4px;text-transform:uppercase;color:#8fe3ff}'
    + '#ap-lmenu button{display:flex;width:100%;justify-content:space-between;gap:12px;padding:9px 10px;border:0;border-radius:8px;background:none;color:inherit;font:inherit;text-align:left;cursor:pointer}'
    + '#ap-lmenu button small{opacity:.6}#ap-lmenu button.on{color:#ff4f8b}#ap-lmenu button.sel,#ap-lmenu button:hover{background:#ffffff1a}'
    + '#ap-lmenu hr{border:0;border-top:1px solid #ffffff22;margin:6px 4px}';
  var lbtn = document.createElement('button'); lbtn.id = 'ap-lang'; lbtn.type = 'button';
  lbtn.addEventListener('click', function (e) { e.stopPropagation(); langMenu(!langOpen); });
  var lmenu = null, langOpen = false, langSel = 0;
  function langBtn() {
    var auto = AUTO[want] && trOn;
    lbtn.innerHTML = '🌐 ' + (AUTO[want] ? AUTO[want][0] : SITE[want]) + (auto ? ' <small>' + T.auto + '</small>' : '');
    lbtn.title = T.langT;
  }
  function langItems() { return lmenu ? [].slice.call(lmenu.querySelectorAll('button')) : []; }
  function langMenu(on) {
    if (!on) { if (lmenu) lmenu.remove(); lmenu = null; langOpen = false; return; }
    mount(); langMenu(false);
    lmenu = document.createElement('div'); lmenu.id = 'ap-lmenu';
    var h = '<b>' + T.langT + '</b>', l;
    for (l in AUTO) h += '<button type="button" data-l="' + l + '"' + (want === l ? ' class="on"' : '') + '>' + AUTO[l][0] + '<small>' + T.auto + '</small></button>';
    for (l in SITE) h += '<button type="button" data-l="' + l + '"' + (want === l ? ' class="on"' : '') + '>' + SITE[l] + '</button>';
    if (AUTO[want]) h += '<hr><button type="button" data-t="1">' + (trOn ? T.orig : T.trn) + '</button>';
    lmenu.innerHTML = h;
    lmenu.addEventListener('click', function (e) {
      var b = e.target.closest('button'); if (!b) return;
      e.stopPropagation();
      if (b.dataset.t) { lsSet('anyplay-tr-off', trOn ? 1 : null); location.reload(); return; }
      langMenu(false); if (b.dataset.l !== want || (AUTO[want] && !trOn)) langChoose(b.dataset.l);
    });
    document.body.appendChild(lmenu); langOpen = true;
    var items = langItems(); langSel = Math.max(0, items.findIndex(function (b) { return b.classList.contains('on'); })); langMove(0);
  }
  function langMove(d) {
    var items = langItems(); if (!items.length) return;
    langSel = (langSel + d + items.length) % items.length;
    items.forEach(function (b, i) { b.classList.toggle('sel', i === langSel); });
    items[langSel].scrollIntoView({ block: 'nearest' });
  }
  function langPick() { var b = langItems()[langSel]; if (b) b.click(); }
  function langKey(e) {
    if (!langOpen) return false;
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { if (performance.now() - padT > 400) langMove(e.key === 'ArrowDown' ? 1 : -1); return true; }
    if (e.key === 'Enter' || e.key === ' ') { if (performance.now() - padT > 400) langPick(); return true; }
    if (e.key === 'Escape' || e.code === 'KeyL') { langMenu(false); return true; }
    return false;
  }
  addEventListener('click', function (e) { if (langOpen && lmenu && !lmenu.contains(e.target)) langMenu(false); }, true);

  // ── автопереклад сторінки ──
  var userOff = !!lsGet('anyplay-tr-off'), srvOff = !!lsGet('anyplay-tr-srvoff-' + want);
  var trOn = !!AUTO[want] && !userOff && !srvOff && !redirect;
  var dict = {}, back = {}, srv = {}, mode = 'server', SRC = AUTO[want] ? AUTO[want][1] : 'en';
  var HAS = SRC === 'ru' ? /[А-Яа-яЁё]/ : /[A-Za-z]/;
  var SKIP = /^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA|CODE|PRE|INPUT|SELECT|OPTION)$/;
  var ATTRS = ['placeholder', 'aria-label', 'title', 'alt'];
  var done = new WeakMap(), adone = new WeakMap(), orig = new WeakMap();
  var miss = {}, tries = {}, flushT = 0, scanT = 0, saveT = 0;
  function norm(s) { return s.replace(/\s+/g, ' ').trim(); }
  function mine(el) { return !!el.closest('#ap-cur,#ap-help,#ap-bar,#ap-lang,#ap-lmenu,[translate=no],[contenteditable=true]'); }
  function ask(k) { if (!dict[k] && !miss[k] && (tries[k] || 0) < 6) { miss[k] = 1; if (!flushT) flushT = setTimeout(flush, 350); } }
  // Пошук сайту підсвічує збіг через <mark> і ділить назву на шматки: «Кокаиновые |фламинго|». Перекладаємо назву цілою
  // і ділимо переклад там само, а не шлемо уривки слів на сервер.
  function markRoot(p) { return p.tagName === 'MARK' ? p.parentElement : p.firstElementChild && p.querySelector(':scope > mark') ? p : null; }
  function cutAt(full, d, i) {   // місце в перекладі, що відповідає місцю i в назві
    if (i <= 0) return 0; if (i >= full.length) return d.length;
    var a = full.split(' '), b = d.split(' '), x = 0, y = 0;
    if (a.length !== b.length) return Math.round(i * d.length / full.length);
    for (var w = 0; w < a.length; w++) {
      if (i <= x + a[w].length) return y + Math.round((i - x) * b[w].length / (a[w].length || 1));
      x += a[w].length + 1; y += b[w].length + 1;
    }
    return d.length;
  }
  function doMark(root) {
    var w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), list = [], full = '', n;
    while ((n = w.nextNode())) { var o = done.get(n) === n.nodeValue && orig.has(n) ? orig.get(n) : n.nodeValue; list.push([n, o, full.length]); full += o; }
    var k = norm(full); if (!k || k !== full || k.length > 300 || !HAS.test(k)) return;
    var d = dict[k]; if (!d) { ask(k); return; }
    list.forEach(function (x) {
      var out = d.slice(cutAt(full, d, x[2]), cutAt(full, d, x[2] + x[1].length));
      orig.set(x[0], x[1]); done.set(x[0], out); if (x[0].nodeValue !== out) x[0].nodeValue = out;
    });
  }
  function doText(n) {
    var p = n.parentElement, v = n.nodeValue; if (!p || SKIP.test(p.tagName) || done.get(n) === v || mine(p)) return;
    var mr = markRoot(p); if (mr) { doMark(mr); return; }
    var k = norm(v); if (back[k] && back[k] !== k) k = back[k];
    if (!k || k.length > 1500 || !HAS.test(k)) return;
    var d = dict[k]; if (!d) { ask(k); return; }
    if (norm(v) === d) { done.set(n, v); return; }
    var out = v.match(/^\s*/)[0] + d + v.match(/\s*$/)[0]; done.set(n, out); n.nodeValue = out;
  }
  function doAttrs(el) {
    if (mine(el)) return;
    var rec = adone.get(el) || {};
    ATTRS.forEach(function (a) {
      var v = el.getAttribute(a); if (!v || rec[a] === v) return;
      var k = norm(v); if (back[k] && back[k] !== k) k = back[k];
      if (!k || k.length > 1500 || !HAS.test(k)) return;
      var d = dict[k]; if (!d) { ask(k); return; }
      rec[a] = d; if (v !== d) el.setAttribute(a, d);
    });
    adone.set(el, rec);
  }
  function scan(root) {
    if (!trOn || !root) return;
    if (root.nodeType === 3) { doText(root); return; }
    if (root.nodeType !== 1) return;
    var w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), n;
    while ((n = w.nextNode())) doText(n);
    if (root.matches && root.matches('[placeholder],[aria-label],[title],[alt]')) doAttrs(root);
    root.querySelectorAll('[placeholder],[aria-label],[title],[alt]').forEach(doAttrs);
  }
  function rescan() { if (!scanT) scanT = setTimeout(function () { scanT = 0; scan(document.body); }, 120); }
  // відповідь перекладача, яка є помилкою, а не перекладом (MyMemory писав «MYMEMORY WARNING…» замість текстів)
  var BAD = /MYMEMORY|YOU USED ALL AVAILABLE|QUERY LENGTH LIMIT|INVALID LANGUAGE PAIR|TOO MANY REQUESTS|NEXT AVAILABLE IN|<html|<!doctype/i;
  function good(k, v) { return typeof v === 'string' && !!v.trim() && !BAD.test(v) && v.length <= Math.max(60, k.length * 5); }
  function unesc(s) { return s.replace(/&(amp|quot|lt|gt|#39|#x27);/g, function (m, e) { return { amp: '&', quot: '"', lt: '<', gt: '>', '#39': "'", '#x27': "'" }[e]; }); }
  function addTr(tr, manual) {
    var any = false, redo = false;
    for (var k in tr) {
      var v = tr[k]; if (!good(k, v)) continue;
      if (manual) srv[k] = 1; else if (srv[k]) continue;   // словник сервера (вичитаний вручну) головніший
      if (dict[k] !== v) { if (dict[k]) redo = true; dict[k] = v; back[v] = k; any = true; }
    }
    if (redo) { done = new WeakMap(); adone = new WeakMap(); }   // замінити вже показаний гірший переклад
    if (any) { rescan(); if (canvLeft) redrawMap(0); clearTimeout(saveT); saveT = setTimeout(function () { lsSet('anyplay-tr2-' + want, { tr: dict }); }, 1500); }
  }
  function flush() {
    flushT = 0;
    var list = Object.keys(miss).slice(0, 100);
    list.forEach(function (k) { delete miss[k]; tries[k] = (tries[k] || 0) + 1; });
    if (Object.keys(miss).length) flushT = setTimeout(flush, 350);
    if (!list.length) return;
    if (mode === 'server') {
      fetch(SERVER + '/api/sitetr/miss', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ lang: want, texts: list }) })
        .then(function (r) { return r.json(); })
        .then(function (j) {
          if (j.auto === false) { serverOff(); return; }
          addTr(j.tr || {}, true);
          // чого на сервері ще немає, перекладаємо одразу самі (Google з адреси клієнта), щоб не чекати
          var rest = list.filter(function (k) { return !dict[k]; });
          if (rest.length) google(rest);
        })
        .catch(function () { mode = 'direct'; list.forEach(function (k) { tries[k]--; ask(k); }); });
    } else google(list);
  }
  function google(list) {   // запасний шлях без сервера: Google Translate прямо зі сторінки, кількома текстами за раз
    var base = 'https://translate.googleapis.com/translate_a/t?client=gtx&sl=' + SRC + '&tl=' + want, url = base, part = [];
    var go = function (u, p) {
      fetch(u).then(function (r) { return r.json(); }).then(function (j) {
        if (typeof j === 'string') j = [j];
        var tr = {}; p.forEach(function (k, i) { var x = j[i]; if (Array.isArray(x)) x = x[0]; if (typeof x === 'string') tr[k] = unesc(x.trim()); });
        addTr(tr);
      }).catch(function () {});
    };
    list.forEach(function (k) {
      var q = '&q=' + encodeURIComponent(k);
      if (part.length && url.length + q.length > 6000) { go(url, part); url = base; part = []; }
      url += q; part.push(k);
    });
    if (part.length) go(url, part);
  }
  // Назви районів, вулиць і водойм сайт малює на самій карті (canvas), не текстом сторінки: «Залив Гамбит», «О К Р У Г   К Е Л Л И»
  // (великі літери через тонкий пробіл). Підміняємо їх у момент малювання й вимірювання, щоб ширина збігалась.
  var upper = {}, upperN = -1, canv = {};
  // Карта могла намалюватися раніше, ніж прийшов словник (або ніж запустився цей скрипт): тоді просимо її перемалювати назви.
  var canvLeft = true;
  function redrawMap(n) {
    var map = getMap();
    if (!map) { if (n < 40) setTimeout(function () { redrawMap(n + 1); }, 300); return; }
    canvLeft = false;
    // сайт тримає вже намальовані назви картинками в Map з ключем «назва\nшрифт\nрозмір»: на мить підглядаємо, який це Map, і чистимо його
    var get = Map.prototype.get, box = null, name = '';
    try {
      map.getAllLayers().forEach(function (l) {
        var src = l.getSource && l.getSource(), fs = src && src.getFeatures ? src.getFeatures() : [];
        var st = fs[0] && fs[0].get('label') && l.getStyleFunction && l.getStyleFunction(); if (!st) return;
        var res = map.getView().getResolution(); box = null;
        Map.prototype.get = function (k) { if (typeof k === 'string' && name && k.indexOf(name + '\n') === 0) box = this; return get.call(this, k); };
        try { for (var i = 0; i < fs.length && !box; i++) { name = String(fs[i].get('label').n || ''); st(fs[i], res); } } finally { Map.prototype.get = get; }
        if (box) box.clear();
        l.changed();
      });
    } catch (e) { Map.prototype.get = get; }
  }
  function canvasTr(t) {
    if (!trOn || typeof t !== 'string' || !HAS.test(t)) return t;
    var n = Object.keys(dict).length;
    if (n !== upperN) { upperN = n; canv = {}; upper = {}; for (var k in dict) if (k.length < 60) upper[k.toUpperCase()] = dict[k]; }
    if (canv[t]) return canv[t];
    var sep = t.length > 4 && /\s/.test(t[1]) ? t[1] : '', i, p = t;
    if (sep) { for (p = '', i = 0; i < t.length; i++) if (i % 2 === 0) p += t[i]; else if (t[i] !== sep) { p = t; sep = ''; break; } }
    var k2 = norm(p), d = dict[k2] || upper[k2.toUpperCase()]; if (!d) { canvLeft = true; return t; }
    if (k2 === k2.toUpperCase()) d = d.toUpperCase();
    return (canv[t] = sep ? d.split('').join(sep) : d);
  }
  if (AUTO[want]) [window.CanvasRenderingContext2D, window.OffscreenCanvasRenderingContext2D].forEach(function (C) {
    if (C) ['measureText', 'fillText', 'strokeText'].forEach(function (f) {
      var o = C.prototype[f];
      C.prototype[f] = function (t) { var a = [].slice.call(arguments); a[0] = canvasTr(t); return o.apply(this, a); };
    });
  });
  function trStop() { trOn = false; langBtn(); }
  function serverOff() {   // власник вимкнув автопереклад у CRM: показуємо сайт мовою-джерелом
    lsSet('anyplay-tr-srvoff-' + want, 1); lsSet('anyplay-tr2-' + want, null);
    if (trOn) { trStop(); location.reload(); }
  }
  if (AUTO[want] && !userOff && !redirect) {
    lsSet('anyplay-tr-' + want, null);   // старий кеш міг містити помилки перекладача
    var cached = trOn && lsGet('anyplay-tr2-' + want);
    if (cached && cached.tr) addTr(cached.tr);
    new MutationObserver(function (ms) {
      if (!trOn) return;
      ms.forEach(function (m) {
        if (m.type === 'characterData') doText(m.target);
        else if (m.type === 'attributes') doAttrs(m.target);
        else m.addedNodes.forEach(scan);
      });
    }).observe(document.documentElement, { childList: true, subtree: true, characterData: true, attributes: true, attributeFilter: ATTRS });
    fetch(SERVER + '/api/sitetr/' + want, { cache: 'no-cache' }).then(function (r) { return r.json(); }).then(function (j) {
      if (!j.ok) throw 0;
      if (!j.auto) { serverOff(); return; }
      if (srvOff) { lsSet('anyplay-tr-srvoff-' + want, null); location.reload(); return; }   // знову ввімкнули
      addTr(j.tr || {}, true);
    }).catch(function () { if (trOn) { mode = 'direct'; rescan(); } });
  }
  function startLang() { mount(); if (!bar.parentNode) { if (HOST === 'desktop') bar.appendChild(hbtn); bar.appendChild(lbtn); document.body.appendChild(bar); } langBtn(); scan(document.body); }
  if (document.body) startLang(); else document.addEventListener('DOMContentLoaded', startLang);

  // ── клавіатура ──
  var held = {};
  var PAN = { KeyW: [0, -1], ArrowUp: [0, -1], KeyS: [0, 1], ArrowDown: [0, 1], KeyA: [-1, 0], ArrowLeft: [-1, 0], KeyD: [1, 0], ArrowRight: [1, 0] };
  addEventListener('keydown', function (e) {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    if (langKey(e)) { e.preventDefault(); e.stopPropagation(); return; }
    if (e.key === 'Escape' && helpOn && !typing() && !document.querySelector('[role=dialog]')) { hideHelp(); e.preventDefault(); e.stopPropagation(); return; }
    if (e.key === 'Escape') { if (typing() || document.querySelector('[role=dialog]')) { escape(); e.preventDefault(); e.stopPropagation(); } return; }
    if (typing()) return;
    // джойстик через програму теж шле стрілки, Enter і Esc: коли джойстик щойно рухали, ці клавіші вже оброблено вище
    if (performance.now() - padT < 400 && /^(Arrow|Enter$|Escape$|Backspace$)/.test(e.key)) { e.preventDefault(); e.stopPropagation(); return; }
    if (PAN[e.code]) {
      if (!e.repeat) dragBy(-PAN[e.code][0] * 90, -PAN[e.code][1] * 90);   // короткий натиск теж зсуває карту
      held[e.code] = 1; e.preventDefault(); e.stopPropagation(); return;
    }
    var k = e.key;
    if (k === '+' || k === '=' || e.code === 'NumpadAdd' || e.code === 'KeyE') { zoom(1, padOn ? cx : null, padOn ? cy : null); }
    else if (k === '-' || k === '_' || e.code === 'NumpadSubtract' || e.code === 'KeyQ') { zoom(-1, padOn ? cx : null, padOn ? cy : null); }
    else if (e.code === 'KeyM') toggleMenu();
    else if (k === '/' || e.code === 'KeyF') focusSearch();
    else if (e.code === 'KeyH') { toggleHelp(padOn ? 'pad' : 'keys'); e.preventDefault(); e.stopPropagation(); return; }
    else if (e.code === 'KeyL') langMenu(true);
    else return;
    hint('keys'); e.preventDefault(); e.stopPropagation();
  }, true);
  addEventListener('keyup', function (e) { delete held[e.code]; }, true);
  addEventListener('blur', function () { held = {}; dragEnd(); });
  addEventListener('mousemove', function (e) { if (padOn && e.isTrusted) showCur(false); }, true);

  // ── джойстик ──
  // 191 (Юрій: «як карта в самій грі»): лівий стік і хрестовина рухають карту під прицілом посередині, R2 наближає,
  // L2 віддаляє (плавно, поки тримаєш), ✕ відкриває місце під прицілом (приціл «липне» до найближчої позначки), ✕ ще раз —
  // «Знайдено» в картці місця (сайт пам'ятає знайдене). Правий стік — вільний курсор для списку ліворуч і кнопок сайту;
  // над списком стіки його гортають; лівий стік на карті повертає приціл. ○ закриває картку, потім назад у меню.
  // Джерела: програма на комп'ютері сама передає стан джойстика (window.__anyplayPad) — вбудований браузер Qt джойстика
  // не бачить; телефони й браузери — Gamepad API. Розкладка кнопок стандартна (✕ 0, ○ 1, □ 2, △ 3, L1 4, R1 5, L2 6, R2 7…).
  var BI = { CROSS: 0, MOON: 1, BOX: 2, PYRAMID: 3, L1: 4, R1: 5, L2: 6, R2: 7, SHARE: 8, OPTIONS: 9, L3: 10, R3: 11,
    DPAD_UP: 12, DPAD_DOWN: 13, DPAD_LEFT: 14, DPAD_RIGHT: 15, PS: 16, TOUCHPAD: 17 };
  var appPad = null;
  window.__anyplayPad = function (st) {
    st = st || {};
    var bs = []; for (var i = 0; i < 18; i++) bs.push({ pressed: false, value: 0 });
    (st.buttons || []).forEach(function (n) { var k = BI[n]; if (k != null) bs[k] = { pressed: true, value: 1 }; });
    appPad = { connected: true, buttons: bs, axes: [+st.lx || 0, +st.ly || 0, +st.rx || 0, +st.ry || 0] };
  };
  var prev = [], rep = {}, last = performance.now(), padT = -1e9, free = false, openId = null, hotT = 0;
  function pressed(gp, i) { var b = gp.buttons[i]; return !!b && (b.pressed || b.value > 0.5); }
  function val(gp, i) { var b = gp.buttons[i]; if (!b) return 0; var v = typeof b.value === 'number' && b.value > 0 ? b.value : (b.pressed ? 1 : 0); return v < 0.08 ? 0 : v; }
  function dz(v) { return Math.abs(v) < 0.18 ? 0 : (v - Math.sign(v) * 0.18) / 0.82; }
  // центр видимої частини карти: без бічного списку сайту, якщо він відкритий
  function aim() {
    var v = viewport(); if (!v) return [innerWidth / 2, innerHeight / 2];
    var r = v.getBoundingClientRect(), left = r.left, a = document.querySelector('aside');
    if (a) {
      var q = a.getBoundingClientRect();
      if (q.width && q.right > left + 8 && q.left <= left + 2 && q.width < r.width * 0.6 && getComputedStyle(a).visibility !== 'hidden') left = q.right;
    }
    return [(left + r.right) / 2, r.top + r.height / 2];
  }
  function popup() { var p = document.querySelector('.leonida-popup'); return p && p.getBoundingClientRect().width ? p : null; }
  // найближча позначка біля точки екрана (у межах 18 точок); над карткою місця — жодної
  function markerAt(x, y) {
    var map = getMap(); if (!map) return null;
    var el = document.elementFromPoint(x, y); if (el && el.closest('.leonida-popup')) return null;
    var px = pixelOf(map, x, y), best = null, bd = 1e9;
    try {
      map.forEachFeatureAtPixel(px, function (f) {
        var m = f.get('marker'), g = f.getGeometry(); if (!m || !g || g.getType() !== 'Point') return;
        var q = map.getPixelFromCoordinate(g.getCoordinates()), d = Math.hypot(q[0] - px[0], q[1] - px[1]);
        if (d < bd) { bd = d; best = { id: m.id, px: q }; }
      }, { hitTolerance: 18 });
    } catch (e) {}
    if (best) { var b = map.getViewport().getBoundingClientRect(); best.x = best.px[0] + b.left; best.y = best.px[1] + b.top; }
    return best;
  }
  var toastT = 0;
  function note(text, ok) {
    mount(); toast.textContent = text; toast.className = 'on' + (ok ? ' ok' : '');
    var a = aim(); toast.style.left = a[0] + 'px'; toast.style.top = (innerHeight - 120) + 'px';   // унизу над картою: не закриває картку місця
    clearTimeout(toastT); toastT = setTimeout(function () { toast.className = ''; }, 1600);
  }
  // 191 «Маршрут у грі» (лише програма на комп'ютері, var __apRoute): місце з відкритої картки → програма сама ставить
  // мітку на карті гри. Координати — позиція картки на карті (проєкція сайту), назва — з картки.
  function routeGo() {
    var pp = popup(), map = getMap(); if (!pp || !map) return false;
    var pos = null;
    try { map.getOverlays().forEach(function (o) { var e = o.getElement(); if (e && e.contains(pp) && o.getPosition()) pos = o.getPosition(); }); } catch (e) {}
    if (!pos) return false;
    var nm = pp.querySelector('.leonida-popup-name');
    say('route:' + JSON.stringify({ x: Math.round(pos[0] * 10) / 10, y: Math.round(pos[1] * 10) / 10, n: nm ? nm.textContent.trim().slice(0, 80) : '' }));
    note(T.rtGo, true);
    return true;
  }
  setInterval(function () {   // кнопка в картці місця
    if (!window.__apRoute) return;
    var pp = popup(); if (!pp || pp.querySelector('.ap-route')) return;
    var body = pp.querySelector('.leonida-popup-body') || pp;
    var b = document.createElement('button'); b.type = 'button'; b.className = 'ap-route';
    b.innerHTML = '<kbd>□</kbd><span></span>'; b.lastChild.textContent = T.rt;
    b.addEventListener('click', function (e) { e.preventDefault(); e.stopPropagation(); routeGo(); });
    body.appendChild(b);
  }, 300);
  function cross() {   // ✕
    var el = document.elementFromPoint(cx, cy), inPop = !!(el && el.closest('.leonida-popup'));
    if (free && !inPop && !onMap(cx, cy)) { clickAt(cx, cy); return; }               // курсор на списку чи кнопці сайту
    if (free && inPop && !el.closest('.leonida-popup-found')) { clickAt(cx, cy); return; }   // кнопка в картці місця
    var pp = popup(), fb = pp && pp.querySelector('.leonida-popup-found'), m = inPop ? null : markerAt(cx, cy);
    if (fb && (!m || m.id === openId)) {
      // картка відкрита поруч із прицілом (а не десь за краєм екрана) — позначити «Знайдено» або зняти позначку
      var r = pp.getBoundingClientRect();
      if (inPop || (cx > r.left - 150 && cx < r.right + 150 && cy > r.top - 150 && cy < r.bottom + 220)) {
        fb.click();
        setTimeout(function () { var on = fb.getAttribute('aria-pressed') === 'true'; note(on ? '✓ ' + T.fOn : T.fOff, on); }, 80);
        return;
      }
    }
    if (m) { openId = m.id; clickAt(m.x, m.y); return; }
    openId = null; clickAt(cx, cy);
  }
  // вікно сайту поверх карти (вхід, «Збережено в цьому браузері»…): хрестовина або стік вибирає кнопку, ✕ натискає, ○ закриває
  function modal() {
    var d = [].slice.call(document.querySelectorAll('[role=dialog],[role=alertdialog]')).filter(function (e) {
      return e.getBoundingClientRect().width > 0 && !e.closest('.leonida-popup') && getComputedStyle(e).visibility !== 'hidden';
    });
    return d[d.length - 1] || null;
  }
  var focEl = null;
  function modalPick(md, step) {
    var bs = [].slice.call(md.querySelectorAll('button,a[href],input,[role=button]')).filter(function (e) {
      var r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0 && !e.disabled;
    });
    if (!bs.length) return null;
    var cur0 = bs.indexOf(focEl && md.contains(focEl) ? focEl : document.activeElement);
    var i = cur0 < 0 ? 0 : Math.max(0, Math.min(bs.length - 1, cur0 + step));
    if (focEl) focEl.classList.remove('ap-foc');
    focEl = bs[i]; focEl.classList.add('ap-foc'); try { focEl.focus({ preventScroll: true }); } catch (e) {}
    return focEl;
  }
  function zoomBy(d, x, y) {   // плавний зум на d рівнів біля точки
    var map = getMap();
    if (!map) return false;
    var view = actBegin(map), z = view.getZoom(); if (z == null) return true;
    var nz = Math.max(view.getMinZoom(), Math.min(view.getMaxZoom(), z + d)); if (nz === z) return true;
    try { view.cancelAnimations(); } catch (e) {}
    view.adjustResolution(Math.pow(2, z - nz), map.getCoordinateFromPixel(pixelOf(map, x, y)));
    return true;
  }
  function tick(now) {
    var dt = Math.min(0.05, (now - last) / 1000); last = now;
    // клавіші, що тримають: плавний рух карти
    var kx = 0, ky = 0;
    for (var c in held) { kx += PAN[c][0]; ky += PAN[c][1]; }
    if (kx || ky) dragBy(-kx * 650 * dt, -ky * 650 * dt);
    var pads = appPad ? [appPad] : (navigator.getGamepads ? navigator.getGamepads() : []);
    for (var p = 0; p < pads.length; p++) {
      var gp = pads[p]; if (!gp || !gp.connected) continue;
      var pr = prev[p] || []; var now2 = [];
      for (var i = 0; i < gp.buttons.length; i++) now2[i] = pressed(gp, i);
      var down = function (i) { return now2[i] && !pr[i]; };
      var lx = dz(gp.axes[0] || 0), ly = dz(gp.axes[1] || 0), rx = dz(gp.axes[2] || 0), ry = dz(gp.axes[3] || 0);
      var any = lx || ly || rx || ry || now2.some(Boolean);
      if (any) { padT = now; if (!padOn) { free = false; showCur(true); } hint('pad'); }
      if (langOpen) {   // відкрите меню мови: хрестовина або стік вибирає, ✕ — вибрати, ○ — закрити
        var mv = (down(13) ? 1 : 0) - (down(12) ? 1 : 0);
        if (!mv && Math.abs(ly) > 0.6) { if (!rep[p + ':ly'] || now - rep[p + ':ly'] > 260) { rep[p + ':ly'] = now; mv = ly > 0 ? 1 : -1; } } else if (!ly) delete rep[p + ':ly'];
        if (mv) langMove(mv);
        if (down(0)) langPick();
        if (down(1) || down(8)) langMenu(false);
        prev[p] = now2; continue;
      }
      var md = modal();
      if (md) {
        cur.style.visibility = 'hidden';
        var st2 = (down(15) || down(13) ? 1 : 0) - (down(14) || down(12) ? 1 : 0), sv = Math.abs(lx) > Math.abs(ly) ? lx : ly;
        if (!st2 && Math.abs(sv) > 0.6) { if (!rep[p + ':md'] || now - rep[p + ':md'] > 300) { rep[p + ':md'] = now; st2 = sv > 0 ? 1 : -1; } } else if (!sv) delete rep[p + ':md'];
        if (st2 || (any && !(focEl && md.contains(focEl)))) modalPick(md, st2);
        if (down(0)) { var t = focEl && md.contains(focEl) ? focEl : modalPick(md, 0); if (t) { if (/^INPUT$/.test(t.tagName)) t.focus(); else t.click(); } }
        if (down(1)) escape();
        prev[p] = now2; continue;
      }
      cur.style.visibility = '';
      if (focEl) { focEl.classList.remove('ap-foc'); focEl = null; }
      // правий стік — вільний курсор; біля краю карти карта їде сама
      if (rx || ry) {
        if (!free) { free = true; cur.classList.remove('x', 'hot'); }
        var sp = 1100 * dt;
        cx = Math.max(4, Math.min(innerWidth - 4, cx + rx * Math.abs(rx) * sp * 1.6));
        cy = Math.max(4, Math.min(innerHeight - 4, cy + ry * Math.abs(ry) * sp * 1.6));
        if (onMap(cx, cy)) {
          var ex = cx < 40 ? -1 : cx > innerWidth - 40 ? 1 : 0, ey = cy < 40 ? -1 : cy > innerHeight - 40 ? 1 : 0;
          if (ex || ey) dragBy(-ex * 700 * dt, -ey * 700 * dt);
        }
      }
      // лівий стік і хрестовина — рух карти під прицілом (вільний курсор над списком — гортати список)
      var mx = lx * Math.abs(lx) + (now2[15] ? 1 : 0) - (now2[14] ? 1 : 0), my = ly * Math.abs(ly) + (now2[13] ? 1 : 0) - (now2[12] ? 1 : 0);
      mx = Math.max(-1, Math.min(1, mx)); my = Math.max(-1, Math.min(1, my));
      if (mx || my) {
        if (free && !onMap(cx, cy) && my && scrollAt(cx, cy, my * 900 * dt)) {}
        else { free = false; dragBy(-mx * 1000 * dt, -my * 1000 * dt); }
      }
      if (down(10) || down(11)) free = false;   // натиснути стік — приціл знову посередині
      if (padOn && !free) { var a2 = aim(); cx = a2[0]; cy = a2[1]; cur.classList.add('x'); }
      if (padOn) place();
      // R2 наближає, L2 віддаляє: плавно, швидше, чим сильніше тиснеш; R1 і L1 — на крок
      var zv = val(gp, 7) - val(gp, 6);
      if (zv) { if (!zoomBy(zv * 2.4 * dt, cx, cy)) { var zk = p + ':z' + (zv > 0 ? 1 : -1); if (!rep[zk] || now - rep[zk] > 260) { rep[zk] = now; zoom(zv > 0 ? 1 : -1, cx, cy); } } }
      [[5, 1], [4, -1]].forEach(function (z) {
        var key = p + ':' + z[0];
        if (now2[z[0]]) { if (!rep[key] || now - rep[key] > 220) { rep[key] = now; zoom(z[1], cx, cy); } }
        else delete rep[key];
      });
      // Share / Create — мова сайту, але лише коротке натискання без інших кнопок: Create + △ у програмі — швидка карта,
      // утримання Create — меню AnyPlay
      if (down(8)) { rep[p + ':sh'] = now; rep[p + ':shx'] = 0; }
      if (now2[8] && now2.some(function (v, i) { return v && i !== 8; })) rep[p + ':shx'] = 1;
      if (!now2[8] && pr[8] && !rep[p + ':shx'] && now - (rep[p + ':sh'] || 0) < 800) langMenu(true);
      if (!now2[8]) {
        if (down(0)) cross();
        if (down(1)) escape();
        if (down(3)) toggleMenu();
        if (down(2)) { if (!(window.__apRoute && popup() && routeGo())) focusSearch(); }
        if (down(9)) say('game');
      }
      prev[p] = now2;
    }
    // приціл світиться, коли під ним є місце
    if (padOn && now - hotT > 110) {
      hotT = now; cur.classList.toggle('hot', !free && !!markerAt(cx, cy));
      var ue = document.elementFromPoint(cx, cy);   // приціл над карткою місця — ледь видно, щоб не заважав читати
      cur.classList.toggle('dim', !free && !!(ue && ue.closest('.leonida-popup')));
    }
    requestAnimationFrame(tick);
  }
  requestAnimationFrame(tick);
  // телефон: кнопки джойстика приходять від сторінки меню AnyPlay (стрілки рухають карту, ✕ наближає).
  // Якщо сторінка карти сама бачить джойстик (Gamepad API), ці повідомлення — повтор тих самих натисків, пропускаємо.
  addEventListener('message', function (e) {
    var c = e.data && e.data.anyplayMapPad; if (!c || e.source !== parent) return;
    if (performance.now() - padT < 400) return;
    var D = { up: [0, -1], down: [0, 1], left: [-1, 0], right: [1, 0] };
    if (langOpen) { if (c === 'up' || c === 'down') langMove(c === 'down' ? 1 : -1); else if (c === 'ok') langPick(); return; }
    if (D[c]) dragBy(-D[c][0] * 160, -D[c][1] * 160);
    else if (c === 'ok') zoom(1);
  });
  addEventListener('gamepadconnected', function () { free = false; showCur(true); hint('pad'); });
  say('ready:' + HOST);
})();
