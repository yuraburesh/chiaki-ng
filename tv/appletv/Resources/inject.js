/* Скрипт сторінки для застосунків Rezka і Liveball на Apple TV.
   Застосунок викликає його після кожного завантаження: прибирає рекламу, клікає під курсором, шукає відео
   для плеєра Apple TV і сам проходить перевірку «не бот» (Anubis), якщо сайт її покаже. */
(function () {
  if (window.__tv) { window.__tv.sweep(document); return; }
  var host = location.hostname;
  function bridge(cmd, arg) { var i = document.createElement("iframe"); i.style.display = "none"; i.src = "tvbridge://" + cmd + "?" + encodeURIComponent(arg || ""); document.documentElement.appendChild(i); setTimeout(function () { i.remove(); }, 50); }

  var AD_URL = /(stawki|stawkibet|catfish|branding|creative_id=|\/albert\?|lbnet\.top\/st\/|lbnet\.top\/liveball\/img\/bc\/|doubleclick|googlesyndication|adservice|\/ads?\/|popunder|1win|mostbet|pin-?up|favbet|parimatch)/i;
  var css = document.createElement("style");
  css.textContent =
    'iframe[src*="bet" i],a[href*="creative_id" i],.lb-bk,[class^="lb-bk"],' +
    '[class*="adsbox" i],[id^="ad-" i],[class*="-ads" i],ins.adsbygoogle{display:none!important}' +
    'html,body{background-image:none!important}' + (localStorage.getItem("__tv_hide") ? localStorage.getItem("__tv_hide") + "{display:none!important}" : "");
  (document.head || document.documentElement).appendChild(css);

  function srcOf(el) { return el.getAttribute && (el.getAttribute("src") || el.getAttribute("data-src") || el.getAttribute("href") || ""); }
  // піднятися до всього рекламного блоку: обгортка без тексту й корисних картинок
  function shell(el) {
    var best = el, p = el.parentNode;
    function clean(n) {
      if (/\S/.test((n.innerText || "").replace(/\s+/g, " "))) return false;
      var m = n.querySelectorAll("img,video,iframe,canvas");
      for (var q = 0; q < m.length; q++) if (!AD_URL.test(srcOf(m[q]))) return false;
      return true;
    }
    while (p && p.nodeType === 1 && !/^(BODY|HTML|MAIN)$/.test(p.nodeName) && clean(p)) { best = p; p = p.parentNode; }
    return best;
  }
  function sweep(root) {
    try {
      var els = (root.querySelectorAll ? root : document).querySelectorAll("img,iframe,a[href],source,video[src],embed,object");
      for (var i = 0; i < els.length; i++) {
        var u = srcOf(els[i]);
        if (u && AD_URL.test(u)) { var s = shell(els[i]); if (s && s.parentNode) s.parentNode.removeChild(s); }
      }
      var fx = document.querySelectorAll("div,section,aside,a");
      for (var j = 0; j < fx.length; j++) {
        var st = getComputedStyle(fx[j]);
        if ((st.position === "fixed" || st.position === "sticky") && +st.zIndex > 900 && !/\S/.test(fx[j].innerText || "") && fx[j].querySelector("img,iframe")) fx[j].remove();
      }
    } catch (e) {}
  }
  window.open = function (u) { return null; };       // спливаючі вікна з рекламою

  // ---------- перевірка «не бот» ----------
function sha256hex(str) {
  function R(n, x) { return (x >>> n) | (x << (32 - n)); }
  var K = [], H = [], p = 0, c = 2;
  while (p < 64) { var ok = true; for (var d = 2; d * d <= c; d++) if (c % d === 0) { ok = false; break; }
    if (ok) { if (p < 8) H[p] = (Math.pow(c, .5) * 4294967296) | 0; K[p++] = (Math.pow(c, 1 / 3) * 4294967296) | 0; } c++; }
  var b = unescape(encodeURIComponent(str)), l = b.length * 8, w = [];
  for (var i = 0; i < b.length; i++) w[i >> 2] |= b.charCodeAt(i) << ((3 - i % 4) * 8);
  w[l >> 5] |= 0x80 << (24 - l % 32); w[((l + 64 >> 9) << 4) + 15] = l;
  for (i = 0; i < w.length; i += 16) {
    var W = [], a = H.slice(0);
    for (var j = 0; j < 64; j++) {
      if (j < 16) W[j] = w[i + j] | 0;
      else W[j] = (R(17, W[j-2]) ^ R(19, W[j-2]) ^ (W[j-2] >>> 10)) + W[j-7] + (R(7, W[j-15]) ^ R(18, W[j-15]) ^ (W[j-15] >>> 3)) + W[j-16] | 0;
      var t1 = a[7] + (R(6, a[4]) ^ R(11, a[4]) ^ R(25, a[4])) + ((a[4] & a[5]) ^ (~a[4] & a[6])) + K[j] + W[j] | 0;
      var t2 = (R(2, a[0]) ^ R(13, a[0]) ^ R(22, a[0])) + ((a[0] & a[1]) ^ (a[0] & a[2]) ^ (a[1] & a[2])) | 0;
      a = [t1 + t2 | 0].concat(a.slice(0, 7)); a[4] = a[4] + t1 | 0;
    }
    for (j = 0; j < 8; j++) H[j] = H[j] + a[j] | 0;
  }
  var o = ""; for (i = 0; i < 8; i++) o += ("00000000" + (H[i] >>> 0).toString(16)).slice(-8);
  return o;
}
  function anubis() {
    var el = document.getElementById("anubis_challenge"); if (!el || window.__tvAnubis) return; window.__tvAnubis = 1;
    try {
      var data = JSON.parse(el.textContent), ch = data.challenge || {}, rules = data.rules || {};
      var pre = ""; try { pre = JSON.parse(document.getElementById("anubis_base_prefix").textContent) || ""; } catch (e) {}
      var rnd = typeof ch === "string" ? ch : ch.randomData, diff = rules.difficulty || ch.difficulty || 4;
      var zeros = new Array(diff + 1).join("0"), nonce = 0, hash = "", t0 = Date.now();
      (function step() {
        for (var k = 0; k < 3000; k++, nonce++) { hash = sha256hex(rnd + nonce); if (hash.indexOf(zeros) === 0) break; }
        if (hash.indexOf(zeros) !== 0) { setTimeout(step, 0); return; }
        var back = location.pathname.indexOf("/.within.website/") === 0 ? "/" : location.href;
        setTimeout(function () {
          location.href = pre + "/.within.website/x/cmd/anubis/api/pass-challenge?" + (ch.id ? "id=" + encodeURIComponent(ch.id) + "&" : "") +
            "response=" + hash + "&nonce=" + nonce + "&redir=" + encodeURIComponent(back) + "&elapsedTime=" + (Date.now() - t0 + 1200);
        }, 1200);
      })();
    } catch (e) {}
  }

  // ---------- відео для плеєра Apple TV ----------
  function videos() {
    var out = [], seen = {};
    function add(u) { if (u && !seen[u] && /^https?:/.test(u) && !AD_URL.test(u)) { seen[u] = 1; out.push(u); } }
    [].forEach.call(document.querySelectorAll("video,video source"), function (v) { add(v.currentSrc || v.src || v.getAttribute("src")); });
    try { performance.getEntriesByType("resource").forEach(function (r) { if (/\.(m3u8|mp4)(\?|$)/i.test(r.name)) add(r.name); }); } catch (e) {}
    return out.reverse().slice(0, 6);
  }
  var _play = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function () {
    var self = this, r = _play.apply(this, arguments);
    setTimeout(function () { var u = self.currentSrc || self.src; if (u && /^https?:/.test(u) && !AD_URL.test(u) && self.duration !== 0) { try { self.pause(); } catch (e) {} bridge("play", u); } }, 600);
    return r;
  };

  // ---------- курсор ----------
  function at(fx, fy) {
    var x = fx * window.innerWidth, y = fy * window.innerHeight, doc = document, el = doc.elementFromPoint(x, y);
    for (var d = 0; d < 4 && el && el.tagName === "IFRAME"; d++) {
      var r = el.getBoundingClientRect(), inner = null;
      try { inner = el.contentDocument; } catch (e) {}
      if (!inner) return { frame: el };
      x -= r.left; y -= r.top; doc = inner; el = inner.elementFromPoint(x, y);
    }
    return { el: el, x: x, y: y, doc: doc };
  }
  function cssPath(el) {
    var parts = [];
    while (el && el.nodeType === 1 && el.tagName !== "BODY" && parts.length < 6) {
      var s = el.tagName.toLowerCase();
      if (el.id) { parts.unshift(s + "#" + CSS.escape(el.id)); break; }
      var c = (el.className && typeof el.className === "string") ? el.className.trim().split(/\s+/).slice(0, 2) : [];
      if (c.length) s += "." + c.map(function (x) { return CSS.escape(x); }).join(".");
      parts.unshift(s); el = el.parentElement;
    }
    return parts.join(" > ");
  }
  window.__tv = {
    sweep: function (d) { sweep(d || document); anubis(); },
    click: function (fx, fy) {
      var h = at(fx, fy);
      if (h.frame) { var src = h.frame.src || h.frame.getAttribute("src"); return src ? "frame:" + src : ""; }
      var el = h.el; if (!el) return "";
      var inp = el.closest ? el.closest("input,textarea,[contenteditable=true]") : null;
      if (inp && !/^(button|submit|checkbox|radio|range|color|file|image|reset)$/i.test(inp.type || "")) {
        window.__tvInput = inp; inp.focus(); return "input:" + (inp.value || "") + "\n" + (inp.placeholder || inp.getAttribute("aria-label") || inp.name || "");
      }
      var opts = { bubbles: true, cancelable: true, view: h.doc.defaultView, clientX: h.x, clientY: h.y };
      ["pointerdown", "mousedown", "pointerup", "mouseup"].forEach(function (t) { try { el.dispatchEvent(new (t.indexOf("pointer") === 0 && window.PointerEvent ? PointerEvent : MouseEvent)(t, opts)); } catch (e) {} });
      el.click();
      return "ok";
    },
    type: function (v, submit) {
      var i = window.__tvInput; if (!i) return;
      var set = Object.getOwnPropertyDescriptor(i.tagName === "TEXTAREA" ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype, "value");
      try { set.set.call(i, v); } catch (e) { i.value = v; }
      i.dispatchEvent(new Event("input", { bubbles: true })); i.dispatchEvent(new Event("change", { bubbles: true }));
      if (submit) {
        ["keydown", "keypress", "keyup"].forEach(function (t) { i.dispatchEvent(new KeyboardEvent(t, { key: "Enter", keyCode: 13, which: 13, bubbles: true })); });
        if (i.form) { try { i.form.requestSubmit ? i.form.requestSubmit() : i.form.submit(); } catch (e) { i.form.submit(); } }
      }
    },
    hover: function (fx, fy) {
      var h = at(fx, fy), el = h.el; if (!el) return "";
      var link = el.closest && el.closest("a[href],button,[onclick],[role=button],input,select,label,.btn,[class*=item]");
      return link ? "pointer" : "";
    },
    hide: function (fx, fy) {
      var h = at(fx, fy), el = h.frame || h.el; if (!el || el === document.body) return "";
      var p = cssPath(el); el.style.display = "none";
      var cur = localStorage.getItem("__tv_hide"); localStorage.setItem("__tv_hide", cur ? cur + "," + p : p); return p;
    },
    unhide: function () { localStorage.removeItem("__tv_hide"); },
    videos: function () { return JSON.stringify(videos()); },
    zoom: function (z) { document.documentElement.style.zoom = z / 100; }
  };
  var pend = [], t = 0;
  new MutationObserver(function (ms) {
    ms.forEach(function (m) { m.addedNodes.forEach(function (n) { if (n.nodeType === 1) pend.push(n); }); });
    if (!t) t = setTimeout(function () { var l = pend; pend = []; t = 0; l.forEach(function (n) { if (n.isConnected) sweep(n.parentNode || n); }); }, 300);
  }).observe(document.documentElement, { childList: true, subtree: true });
  sweep(document); anubis();
})();
