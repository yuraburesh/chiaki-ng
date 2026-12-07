// AnyPlay 166: мова сторінок (сайт, міні-застосунки Telegram, сторінка в програмі на телефоні).
// Тексти в коді — українською, обгорнуті в T('…'); переклади — i18n/<мова>.js (window.I18N = {«укр»: «переклад»}).
// Мова: ?lang= → вибір користувача → мова Telegram → мови браузера → країна (регіон мови, часовий пояс) → англійська.
(function () {
  var SUP = ['uk', 'en', 'de', 'es', 'pt', 'pl', 'ru'];
  var NAMES = { uk: 'Українська', en: 'English', de: 'Deutsch', es: 'Español', pt: 'Português', pl: 'Polski', ru: 'Русский' };
  var REG = { UA: 'uk', PL: 'pl', DE: 'de', AT: 'de', CH: 'de', LI: 'de', LU: 'de', ES: 'es', MX: 'es', AR: 'es', CO: 'es', CL: 'es',
    PE: 'es', VE: 'es', EC: 'es', UY: 'es', PY: 'es', BO: 'es', CR: 'es', CU: 'es', DO: 'es', GT: 'es', HN: 'es', NI: 'es', PA: 'es',
    SV: 'es', PR: 'es', PT: 'pt', BR: 'pt', AO: 'pt', MZ: 'pt', RU: 'ru', BY: 'ru', KZ: 'ru', KG: 'ru' };
  var TZ = [[/^Europe\/(Kyiv|Kiev|Uzhgorod|Zaporozhye|Simferopol)$/, 'uk'], [/^Europe\/Warsaw$/, 'pl'],
    [/^Europe\/(Berlin|Vienna|Zurich|Busingen|Vaduz|Luxembourg)$/, 'de'], [/^(Europe\/Madrid|Atlantic\/Canary|Africa\/Ceuta)$/, 'es'],
    [/^America\/(Mexico_City|Monterrey|Cancun|Tijuana|Bogota|Lima|Santiago|Caracas|Guayaquil|Montevideo|Asuncion|La_Paz|Costa_Rica|Havana|Santo_Domingo|Guatemala|Tegucigalpa|Managua|Panama|El_Salvador|Puerto_Rico|Argentina\/.*|Buenos_Aires)$/, 'es'],
    [/^(Europe\/Lisbon|Atlantic\/(Azores|Madeira)|America\/(Sao_Paulo|Fortaleza|Recife|Bahia|Belem|Manaus|Cuiaba|Porto_Velho|Boa_Vista|Rio_Branco|Maceio|Araguaina|Campo_Grande|Santarem|Noronha)|Africa\/(Luanda|Maputo))$/, 'pt'],
    [/^(Europe\/(Moscow|Minsk|Kaliningrad|Samara|Volgograd|Kirov|Astrakhan|Saratov|Ulyanovsk)|Asia\/(Almaty|Bishkek|Yekaterinburg|Novosibirsk|Omsk|Krasnoyarsk|Irkutsk|Vladivostok))$/, 'ru']];
  function pick(c) { c = String(c || '').toLowerCase().split(/[-_]/)[0]; return SUP.indexOf(c) >= 0 ? c : ''; }
  function store(k, v) { try { if (v === undefined) return localStorage.getItem(k); if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { return null; } }
  function detect() {
    var q = ''; try { q = new URLSearchParams(location.search).get('lang'); } catch (e) {}
    if (pick(q)) return pick(q);
    var s = store('anyplay_lang'); if (s && s !== 'auto' && pick(s)) return pick(s);
    try { var tu = window.Telegram && Telegram.WebApp && Telegram.WebApp.initDataUnsafe && Telegram.WebApp.initDataUnsafe.user;
      if (tu && pick(tu.language_code)) return pick(tu.language_code); } catch (e) {}
    var langs = (navigator.languages && navigator.languages.length) ? navigator.languages : [navigator.language || ''];
    for (var i = 0; i < langs.length; i++) if (pick(langs[i])) return pick(langs[i]);
    // перекладу для мови пристрою немає — мова за країною: регіон у мові браузера, потім часовий пояс
    for (var j = 0; j < langs.length; j++) { var r = (String(langs[j]).split(/[-_]/)[1] || '').toUpperCase(); if (REG[r]) return REG[r]; }
    try { var tz = Intl.DateTimeFormat().resolvedOptions().timeZone || ''; for (var k = 0; k < TZ.length; k++) if (TZ[k][0].test(tz)) return TZ[k][1]; } catch (e) {}
    return 'en';
  }
  var L = detect();
  window.LANG = L;
  window.LANGS = SUP.map(function (c) { return { code: c, name: NAMES[c] }; });
  try { document.documentElement.lang = L; } catch (e) {}
  // T('текст') або T('текст з {0}', значення): переклад за українським текстом
  window.T = function (k) {
    var d = window.I18N || {}, s = (L !== 'uk' && d[k]) || k;
    if (arguments.length < 2) return s;
    var a = arguments;
    return s.replace(/\{\{|\}\}|\{(\d+)\}/g, function (m, i) { return m === '{{' ? '{' : m === '}}' ? '}' : (a[+i + 1] == null ? '' : a[+i + 1]); });
  };
  // plural(n, 'година', 'години', 'годин'): слово за правилами мови (uk/ru: 1, 21 / 2–4 / 5+; pl: лише 1 / 2–4 / 5+; en, de, es, pt: 1 / решта)
  window.plural = function (n, one, few, many) {
    n = Math.abs(Math.round(n)); var f = n % 10 >= 2 && n % 10 <= 4 && !(n % 100 >= 12 && n % 100 <= 14), w;
    if (L === 'uk' || L === 'ru') w = n % 10 === 1 && n % 100 !== 11 ? one : f ? few : many;
    else if (L === 'pl') w = n === 1 ? one : f ? few : many;
    else w = n === 1 ? one : many;
    return window.T(w);
  };
  window.setLang = function (code) {
    store('anyplay_lang', code && code !== 'auto' ? code : null);
    // у програмі на телефоні: і її власні тексти (сповіщення, вікна) — тією ж мовою
    try { if (window.AnyPlay && window.AnyPlay.action) window.AnyPlay.action('lang', code || 'auto'); } catch (e) {}
    location.reload();
  };
  window.langChoice = function () { var s = store('anyplay_lang'); return s && pick(s) ? pick(s) : 'auto'; };
  // словник перекладу (до виконання скриптів сторінки)
  if (L !== 'uk') {
    var me = document.currentScript && document.currentScript.src || '';
    var base = me ? me.replace(/[^\/]*$/, '') : '';
    document.write('<script src="' + base + 'i18n/' + L + '.js"><\/script>');
  }
  // статичний текст розмітки: вузли тексту й атрибути, точний збіг з ключем
  function walkDom(root) {
    var d = window.I18N; if (!d || L === 'uk') return;
    var w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, null), n;
    while ((n = w.nextNode())) {
      var t = n.nodeValue, k = t.trim();
      if (k && d[k] && n.parentNode && !/^(SCRIPT|STYLE)$/.test(n.parentNode.nodeName)) n.nodeValue = t.replace(k, d[k]);
    }
    var els = root.querySelectorAll ? root.querySelectorAll('[placeholder],[title],[aria-label]') : [];
    for (var i = 0; i < els.length; i++) ['placeholder', 'title', 'aria-label'].forEach(function (a) {
      var v = els[i].getAttribute(a); if (v && d[v.trim()]) els[i].setAttribute(a, d[v.trim()]);
    });
    if (d[document.title]) document.title = d[document.title];
  }
  window.i18nWalk = walkDom;
  document.addEventListener('DOMContentLoaded', function () { walkDom(document.body); });
  // список мов: <select> у вказаному місці
  window.langSelect = function (el) {
    if (!el) return;
    var sel = document.createElement('select');
    sel.className = 'langsel';
    sel.setAttribute('aria-label', 'Language');
    // «авто» показуємо назвою мови, що діє зараз (вибрати конкретну — нижче у списку)
    var opts = [{ code: 'auto', name: '🌐 ' + NAMES[L] }].concat(window.LANGS);
    opts.forEach(function (o) { var op = document.createElement('option'); op.value = o.code; op.textContent = o.code === 'auto' ? o.name : o.name; sel.appendChild(op); });
    sel.value = window.langChoice();
    sel.onchange = function () { window.setLang(sel.value); };
    el.appendChild(sel);
  };
})();
