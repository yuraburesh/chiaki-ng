// AnyPlay для Apple TV: та сама сторінка програми (app.html), що на телефоні й Android TV: бронювання, оплата, баланс,
// друзі, підтримка, карта, профіль, якість, налаштування. На Apple TV немає відкритого WebKit, тож сторінку показує
// FakeWebKit (вбудований у систему UIWebView під виглядом WKWebView). Програма ставиться не з App Store, тож це можна.
//
// Пульт і геймпад: у сторінці немає подій клавіатури від пульта, тож програма сама передає стрілки, OK і «Назад»
// у tv.js (window.__anyplayTvKey). Текст (повідомлення в підтримку, пошта, пароль) вводиться клавіатурою системи.
// Посилання на інші сайти (оплата, Telegram) показуються QR-кодом: їх відкривають на телефоні.
import UIKit
import FakeWebKit
import GameController

/** Головний екран, що живить сторінку програми */
protocol TVWebHost: AnyObject
{
	/** JSON зі станом для сторінки */
	func info() -> String
	/** Команда сторінки (гра, вихід, акаунти тощо) */
	func action(_ name: String, _ arg: String)
}

/** Рядок як літерал JS */
func jsQuote(_ s: String) -> String
{
	let d = try? JSONSerialization.data(withJSONObject: [s])
	let t = d.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
	return String(t.dropFirst().dropLast())
}

func jsonText(_ o: Any) -> String
{
	(try? JSONSerialization.data(withJSONObject: o)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
}

final class TVWebController: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, UIGestureRecognizerDelegate
{
	enum Kind
	{
		/** сторінка програми з пакета (app.html#page) */
		case app(String)
		/** сторінка нашого сервера (/app/…) */
		case server(String)
		/** карта GTA VI (gta6map.io) на весь екран: керування пультом через скрипт керування з нашого сервера */
		case map(URL)
	}

	let kind: Kind
	weak var host: TVWebHost?
	var onClose: (() -> Void)?
	private(set) var web: WKWebView!
	private var handler: TVWeakHandler?
	/** знімки для перевірки: перша вкладка після завантаження */
	var demoTab: String?
	private var demoShown = false

	init(_ kind: Kind, host: TVWebHost?)
	{
		self.kind = kind
		self.host = host
		super.init(nibName: nil, bundle: nil)
		modalPresentationStyle = .fullScreen
	}

	required init?(coder: NSCoder) { fatalError() }

	private var isApp: Bool { if case .app = kind { return true }; return false }
	private var isMap: Bool { if case .map = kind { return true }; return false }

	override func viewDidLoad()
	{
		super.viewDidLoad()
		view.backgroundColor = TV.bg1
		WKWebView.isHiddenByDefault = false
		let cfg = WKWebViewConfiguration()
		let uc = cfg.userContentController
		let h = TVWeakHandler(self)
		handler = h
		uc.add(h, name: "anyplaytv")
		// Без localStorage/sessionStorage тут: старий рушій Apple TV зависає (білий екран), якщо сховище чіпають на самому старті
		// карта: сторінка 960×540, збільшена вдвічі (на 1920 текст задрібний), вікно згоди сайту сховане, бічне меню згорнуте
		uc.addUserScript(WKUserScript(source: isMap ? TVWebController.mapStart + TVWebController.tvStartBody : TVWebController.tvStart, injectionTime: .atDocumentStart, forMainFrameOnly: true))
		switch kind
		{
		case .map:
			uc.addUserScript(WKUserScript(source: TVWebController.mapControl, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
		case .app:
			uc.add(h, name: "anyplay")
			uc.addUserScript(WKUserScript(source: TVWebController.shim(initial: state()), injectionTime: .atDocumentStart, forMainFrameOnly: true))
		case .server:
			uc.addUserScript(WKUserScript(source: serverScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
			// сторінки сервера самі tv.js не підключають: додаємо (він сам не вмикається вдруге)
			if let u = Bundle.main.url(forResource: "tv", withExtension: "js", subdirectory: "web"), let js = try? String(contentsOf: u)
			{
				uc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
			}
		}
		web = WKWebView(frame: view.bounds, configuration: cfg)
		if !useTransform { web.autoresizingMask = [.flexibleWidth, .flexibleHeight] }
		web.isHidden = false
		web.isOpaque = true
		web.backgroundColor = TV.bg1
		web.scrollView.backgroundColor = TV.bg1
		web.scrollView.contentInsetAdjustmentBehavior = .never
		web.scrollView.bounces = false
		// прокручує tv.js (до вибраного елемента), а свайпи пульта — це стрілки
		web.scrollView.panGestureRecognizer.allowedTouchTypes = []
		web.navigationDelegate = self
		view.addSubview(web)
		quietWebGestures()
		if TVWebController.fit == .fixed { fixLayout() }

		// OK на пульті й A на геймпаді. Окремий розпізнавач: інакше натискання забирав сам веб-перегляд і нічого не натискалось
		let ok = UITapGestureRecognizer(target: self, action: #selector(selectTap))
		ok.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
		ok.allowedTouchTypes = []
		view.addGestureRecognizer(ok)
		// ⏯ на пульті: на карті — віддалити
		let pp = UITapGestureRecognizer(target: self, action: #selector(playPause))
		pp.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
		pp.allowedTouchTypes = []
		view.addGestureRecognizer(pp)

		// свайпи по сенсорній панелі пульта — як стрілки
		for (d, n) in [(UISwipeGestureRecognizer.Direction.up, "up"), (.down, "down"), (.left, "left"), (.right, "right")]
		{
			let g = TVSwipe(target: self, action: #selector(swipe(_:)))
			g.direction = d
			g.name = n
			g.delegate = self
			view.addGestureRecognizer(g)
		}

		switch kind
		{
		case .app(let page):
			if let url = Bundle.main.url(forResource: "app", withExtension: "html", subdirectory: "web")
			{
				var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
				// мова сторінки = мова, вибрана в програмі (?lang=); «як у системі» сторінка визначає сама
				if I18n.choice != "auto" { c?.queryItems = [URLQueryItem(name: "lang", value: I18n.choice)] }
				c?.fragment = page
				web.loadFileURL(c?.url ?? url, allowingReadAccessTo: url.deletingLastPathComponent())
			}
		case .server(let path):
			if path.hasPrefix("/app/"), !path.contains(".."), let u = URL(string: Cloud.server + path) { web.load(URLRequest(url: u)) }
		case .map(let u):
			web.load(URLRequest(url: u))
			showMapHint()
		}
	}

	/** Скрипт керування картою з нашого сервера (той самий, що на телефоні й комп'ютері) */
	private static var mapControl: String
	{
		let srv = jsQuote(Cloud.server), lang = jsQuote(I18n.choice == "auto" ? (Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "uk") : I18n.choice)
		return "(function(){try{if(!/(^|\\.)gta6map\\.io$/.test(location.hostname)||window.__anyplayLoad)return;window.__anyplayLoad=1;var S=\(srv),L=\(lang);"
			+ "var s=document.createElement('script');s.src=S+'/app/gta6map/control.js?lang='+encodeURIComponent(L)+'&host=tv&api='+encodeURIComponent(S)+'&v='+Math.floor(Date.now()/36e5);"
			+ "(document.head||document.documentElement).appendChild(s)}catch(e){}})();"
	}

	/** 23.12: карта на телевізорі. Текст сайту на 1920 точок задрібний: сторінка вважає вікно 960×540 і body збільшено вдвічі
	    (vh/vw у стилях сайту ділимо навпіл, як tv.js). Вікно згоди на рекламу (Google) ховаємо: згоди не даємо, пульт до нього
	    не дістає, а за ним не видно карти. Бічне меню згортаємо: пультом ним не користуються, карта на весь екран. */
	private static let mapStart = """
	(function(){
	  if(!/(^|\\.)gta6map\\.io$/.test(location.hostname)||window.__anyplayMapTv)return;window.__anyplayMapTv=1;
	  try{['innerWidth','innerHeight'].forEach(function(k,i){Object.defineProperty(window,k,{configurable:true,get:function(){var e=document.documentElement;return Math.round((i?e.clientHeight:e.clientWidth)/2);}});});}catch(e){}
	  var css=document.createElement('style');
	  css.textContent='html{overflow:hidden!important}body{width:50vw!important;height:50vh!important;min-height:0!important;overflow:hidden!important;transform:scale(2);transform-origin:0 0}'
	    +'html body .fc-consent-root.fc-consent-root.fc-consent-root,html body .fc-dialog-overlay.fc-dialog-overlay.fc-dialog-overlay,'
	    +'html body .fc-dialog-container.fc-dialog-container.fc-dialog-container,html body .fc-ab-root.fc-ab-root.fc-ab-root{display:none!important}';
	  var done=[],re=/(-?\\d*\\.?\\d+)(d|s|l)?(vh|vw|vmin|vmax)\\b/g;
	  var fix=function(t){return t.replace(re,function(m,n,p,u){return (+n/2)+(p||'')+u;});};
	  var walk=function(rs){for(var i=0;i<rs.length;i++){var r=rs[i];if(r.cssRules&&!r.style)walk(r.cssRules);else if(r.style&&/v(h|w|min|max)\\b/.test(r.style.cssText))r.style.cssText=fix(r.style.cssText);}};
	  function halve(){for(var i=0;i<document.styleSheets.length;i++){var sh=document.styleSheets[i];if(done.indexOf(sh)>=0||sh.ownerNode===css)continue;done.push(sh);try{walk(sh.cssRules);}catch(e){}}}
	  function add(){if(!css.parentNode)(document.head||document.documentElement).appendChild(css);halve();}
	  if(document.head)add();else document.addEventListener('DOMContentLoaded',add);
	  document.addEventListener('DOMContentLoaded',halve);
	  var folded=false,n=0,t=setInterval(function(){halve();n++;
	    if(!folded){var b=[].slice.call(document.querySelectorAll('aside button[aria-expanded="true"]')).filter(function(x){return /меню|menu/i.test(x.getAttribute('aria-label')||x.textContent||'');})[0];
	      if(b){b.click();folded=true;setTimeout(function(){dispatchEvent(new Event('resize'));},400);}}
	    if(n>20)clearInterval(t);},1000);
	  addEventListener('load',function(){halve();dispatchEvent(new Event('resize'));});
	})();

	"""

	/** Пульт на карті: стрілки — рухати, OK — ближче, ⏯ — далі (скрипт керування слухає повідомлення й клавіші) */
	private func mapKey(_ n: String)
	{
		switch n
		{
		case "up", "down", "left", "right": eval("window.postMessage({anyplayMapPad:\(jsQuote(n))},'*')")
		case "ok": eval("dispatchEvent(new KeyboardEvent('keydown',{key:'+',code:'NumpadAdd',bubbles:true}))")
		case "out": eval("dispatchEvent(new KeyboardEvent('keydown',{key:'-',code:'NumpadSubtract',bubbles:true}))")
		default: break
		}
	}

	private func showMapHint()
	{
		let l = UILabel()
		l.attributedText = TV.paragraph(tr("Стрілки — рухати карту, OK — ближче, ⏯ — далі, «Назад» — закрити").textGlyphs, size: 26, color: TV.ink, align: .center)
		l.backgroundColor = TV.rgb(0x221d2e, 0.85)
		l.layer.cornerRadius = 22
		l.layer.masksToBounds = true
		l.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(l)
		NSLayoutConstraint.activate([l.centerXAnchor.constraint(equalTo: view.centerXAnchor), l.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -50),
			l.widthAnchor.constraint(equalToConstant: 1100), l.heightAnchor.constraint(equalToConstant: 64)])
		UIView.animate(withDuration: 0.6, delay: 7, options: [], animations: { l.alpha = 0 }) { _ in l.removeFromSuperview() }
	}

	/** Позначка «телевізор» і масштаб сторінки: до будь-якого скрипту сторінки */
	/** -tvfit x2: сторінка завширшки 960 збільшує себе сама (CSS scale у tv.js), рушій малює текст у повній роздільності */
	private static var tvStart: String { (fit == .x2 ? x2Start : "") + tvStartBody }
	/** x2: сторінка вважає вікно вдвічі меншим (960×540), як і є в її пікселях: innerWidth/innerHeight — половина */
	private static let x2Start = "window.__anyplayTvScale = 2;try{['innerWidth','innerHeight'].forEach(function(k,i){Object.defineProperty(window,k,{configurable:true,get:function(){var e=document.documentElement;return Math.round((i?e.clientHeight:e.clientWidth)/2);}});});}catch(e){}\n"
	private static let tvStartBody = """
	(function(){
	  window.__anyplayTvApp = true;
	  var post = function(m){ try { window.webkit.messageHandlers.anyplaytv.postMessage(m); } catch(e) {} };
	  window.__anyplayTvNative = {
	    input: function(j){ post({t: 'input', j: String(j)}); },
	    open: function(u){ post({t: 'open', u: String(u)}); }
	  };
	  // сторінка шириною 960 точок (як на Android TV), збільшена вдвічі на весь екран 1920×1080.
	  // Apple TV viewport не слухає: масштаб робить програма (Fit), а це — для інших систем.
	  var VP = 'width=960, initial-scale=2, minimum-scale=2, maximum-scale=2, user-scalable=no';
	  function fit(){
	    var ms = document.querySelectorAll('meta[name=viewport]');
	    if(!ms.length){ var m = document.createElement('meta'); m.name = 'viewport'; (document.head || document.documentElement).appendChild(m); ms = [m]; }
	    for (var i = 0; i < ms.length; i++) ms[i].setAttribute('content', VP);
	  }
	  fit();
	  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', fit);
	  // посилання в нове вікно — показуємо QR-кодом
	  window.open = function(u){ if (u) post({t: 'open', u: String(u)}); return null; };
	})();
	"""

	/** Сторінка нашого сервера отримує вхід (token) лише на своїй адресі */
	private func serverScript() -> String
	{
		let app = jsonText(["token": Cloud.token, "platform": "tvos", "build": Cloud.build, "native": false])
		let o = URLComponents(string: Cloud.server)
		let w = jsonText(["host": o?.host ?? "", "protocol": (o?.scheme ?? "https") + ":"])
		return "(function(){var w=\(w);if(location.protocol!==w.protocol||location.hostname!==w.host)return;"
			+ "try{Object.defineProperty(window,'AnyPlayApp',{value:Object.freeze(\(app)),writable:false,configurable:false});}catch(e){}})();"
	}

	// ── стан для сторінки програми (як на iPhone: синхронні читання беруть останні значення) ──
	private func state() -> [String: String]
	{
		[
			"info": host?.info() ?? "{}",
			"quality": jsonText(Quality.json),
			"picture": jsonText(Prefs.picture),
			"feel": jsonText(Prefs.feel.merging(["amp": true]) { a, _ in a }),
			"hud": String(Prefs.hud),
			"live": "{}"
		]
	}

	/** Оновити значення в сторінці (стан програми змінився) */
	func push()
	{
		guard isApp, web != nil else { return }
		var js = ""
		for (k, v) in state() { js += "window.__apSet&&window.__apSet(\(jsQuote(k)),\(jsQuote(v)));" }
		web.evaluateJavaScript(js, completionHandler: nil)
	}

	/** Новий стан головного екрана */
	func pushHome(_ json: String)
	{
		push()
		eval("window.__anyplayHome && window.__anyplayHome(\(jsQuote(json)))")
	}

	func eval(_ js: String) { web?.evaluateJavaScript(js, completionHandler: nil) }

	func toast(_ text: String) { eval("typeof toast === 'function' && toast(\(jsQuote(text)))") }

	private static func shim(initial: [String: String]) -> String
	{
		"""
		(function(){
		const st = \(jsonText(initial));
		window.__apSet = function(k, v){ st[k] = v; };
		const post = function(m){ try { window.webkit.messageHandlers.anyplay.postMessage(m); } catch(e) {} };
		const J = function(k){ try { return JSON.parse(st[k] || '{}'); } catch(e) { return {}; } };
		window.AnyPlay = {
		  req: function(id, method, path, body){ post({t: 'req', id: id, method: method, path: path, body: body || ''}); },
		  info: function(){ return st.info; },
		  action: function(n, a){ post({t: 'action', n: String(n), a: String(a == null ? '' : a)}); },
		  haptic: function(){},
		  copy: function(x){ post({t: 'copy', x: String(x)}); },
		  open: function(u){ post({t: 'open', u: String(u)}); },
		  mapCookies: function(id){ post({t: 'mapCookies', id: id}); },
		  setMapCookies: function(id, j){ post({t: 'setMapCookies', id: id, j: String(j)}); },
		  close: function(){ post({t: 'close'}); },
		  share: function(x){ post({t: 'share', x: String(x)}); },
		  sendLog: function(){ post({t: 'sendLog'}); },
		  watch: function(c){ post({t: 'watch', c: String(c)}); },
		  page: function(p){ post({t: 'page', p: String(p)}); },
		  psnLogin: function(c){ post({t: 'psnLogin', c: !!c}); },
		  quality: function(){ return st.quality; },
		  setQuality: function(c){
		    const q = J('quality'); q.auto = c < 0; if(c >= 0) q.level = c;
		    q.name = (q.auto ? 'Авто: ' : '') + ((q.levels || [])[q.level] || {}).title;
		    st.quality = JSON.stringify(q); post({t: 'setQuality', c: c}); return st.quality; },
		  picture: function(){ return st.picture; },
		  setPicture: function(j){ const p = Object.assign(J('picture'), JSON.parse(j || '{}')); st.picture = JSON.stringify(p); post({t: 'setPicture', j: st.picture}); return st.picture; },
		  resetPicture: function(){ const p = Object.assign(J('picture'), {brightness: 0, contrast: 0, saturation: 0, warmth: 0}); st.picture = JSON.stringify(p); post({t: 'setPicture', j: st.picture}); return st.picture; },
		  feel: function(){ return st.feel; },
		  setFeel: function(j){ const f = Object.assign(J('feel'), JSON.parse(j || '{}')); st.feel = JSON.stringify(f); post({t: 'setFeel', j: st.feel}); return st.feel; },
		  feelTest: function(w){},
		  hud: function(){ return +st.hud || 0; },
		  setHud: function(n){ st.hud = String(n); post({t: 'setHud', n: +n}); return +n; },
		  live: function(){ return st.live; },
		  liveDo: function(n, a){ post({t: 'liveDo', n: String(n), a: String(a)}); }
		};
		})();
		"""
	}

	// ── масштаб: сторінка завширшки 960 точок на весь екран, як на Android TV (960×540) ──
	// UIWebView на Apple TV не слухає viewport (знімки 192: ширина 1920, усе вдвічі дрібніше).
	enum Fit: String { case fixed, x2, transform, zoom, css }
	static let fit: Fit = {
		let a = ProcessInfo.processInfo.arguments
		if let i = a.firstIndex(of: "-tvfit"), i + 1 < a.count, let f = Fit(rawValue: a[i + 1]) { return f }
		// x2: заміри на Apple TV 4K (23.12) — край літери 1,5 px проти 3 px у fixed і transform
		return .x2
	}()
	/** Рядок перевірки внизу екрана: лише в симуляторі (знімки CI) або з -tvdebug, у звичайній програмі його немає */
	#if targetEnvironment(simulator)
	static let debugLine = true
	#else
	static let debugLine = ProcessInfo.processInfo.arguments.contains("-tvdebug")
	#endif
	/** fixed не вдався (немає приватного виклику) — тоді запасний transform */
	private var useTransform = TVWebController.fit == .transform

	override func viewDidLayoutSubviews()
	{
		super.viewDidLayoutSubviews()
		guard web != nil, useTransform else { return }
		let b = view.bounds
		guard b.width > 0 else { return }
		let k = b.width / 960
		web.transform = .identity
		web.bounds = CGRect(x: 0, y: 0, width: 960, height: (b.height / k).rounded())
		web.center = CGPoint(x: b.midX, y: b.midY)
		web.transform = CGAffineTransform(scaleX: k, y: k)
		sharpen(web, UIScreen.main.scale * k)
	}

	/** Сторінка завширшки 960 точок, а на екрані — вдвічі більша й чітка: рушію (старий WebKit) задаємо ширину розкладки
	 *  960×540 (_setFixedLayoutSize), а збільшує прокрутка-масштаб, яка перемальовує текст у повній роздільності.
	 *  Простий transform розтягував готову картинку, і текст був мильний (23.12, фото Юрія). */
	private(set) var fixState = "-"
	private func legacyWebView() -> NSObject?
	{
		guard let ui = web.subviews.first(where: { $0.responds(to: NSSelectorFromString("stringByEvaluatingJavaScriptFromString:")) }) else { return nil }
		for docSel in ["_browserView", "_documentView"]
		{
			let ds = NSSelectorFromString(docSel), wsel = NSSelectorFromString("webView")
			guard ui.responds(to: ds), let doc = ui.perform(ds)?.takeUnretainedValue() as? NSObject, doc.responds(to: wsel),
			      let wv = doc.perform(wsel)?.takeUnretainedValue() as? NSObject else { continue }
			return wv
		}
		return nil
	}

	private func fixLayout()
	{
		let b = view.bounds
		guard b.width > 0 else { return }
		let k = b.width / 960
		guard let wv = legacyWebView() else { fixFailed("no-wv"); return }
		let sel = NSSelectorFromString("_setFixedLayoutSize:")
		guard wv.responds(to: sel) else { fixFailed("no-sel"); return }
		typealias SetSize = @convention(c) (AnyObject, Selector, CGSize) -> Void
		let f = unsafeBitCast(wv.method(for: sel), to: SetSize.self)
		// старий WebKit працює у своєму потоці: беремо його замок (сам відпускається наприкінці циклу головного потоку)
		if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "WebThreadLock")
		{
			typealias Lock = @convention(c) () -> Void
			unsafeBitCast(p, to: Lock.self)()
		}
		f(wv, sel, CGSize(width: 960, height: (b.height / k).rounded()))
		let sv = web.scrollView
		sv.minimumZoomScale = k
		sv.maximumZoomScale = k
		// масштаб задаємо так, ніби його зробив жест: тоді UIWebView перемальовує плитки сторінки в новому масштабі,
		// а не розтягує старі (простий setZoomScale давав мильний текст, -tvfit zoom, 23.12)
		let zv = sv.delegate?.viewForZooming?(in: sv)
		sv.delegate?.scrollViewWillBeginZooming?(sv, with: zv)
		sv.setZoomScale(k, animated: false)
		sv.delegate?.scrollViewDidEndZooming?(sv, with: zv, atScale: k)
		sv.contentOffset = .zero
		fixState = "ok t\(tileScale())"
	}

	/** Масштаб плиток рушія (для рядка перевірки в симуляторі): 2 = текст малюється вдвічі детальніше */
	private func tileScale() -> String
	{
		guard let wv = legacyWebView(), wv.responds(to: NSSelectorFromString("window")),
		      let w = wv.perform(NSSelectorFromString("window"))?.takeUnretainedValue() as? NSObject,
		      w.responds(to: NSSelectorFromString("currentTileScale")) else { return "?" }
		typealias GetF = @convention(c) (AnyObject, Selector) -> Float
		let sel = NSSelectorFromString("currentTileScale")
		let ts = unsafeBitCast(w.method(for: sel), to: GetF.self)(w, sel)
		let ss = (w.value(forKey: "screenScale") as? CGFloat) ?? 0
		return String(format: "%.1f/%.1f", ts, ss)
	}

	private func fixFailed(_ why: String)
	{
		fixState = why
		guard !useTransform else { return }
		useTransform = true
		web.autoresizingMask = []
		view.setNeedsLayout()
		view.layoutIfNeeded()
	}

	/** Збільшена сторінка не має бути розмитою: малюємо її шари з більшою роздільністю */
	private func sharpen(_ v: UIView, _ scale: CGFloat)
	{
		v.contentScaleFactor = scale
		v.layer.contentsScale = scale
		for c in v.subviews { sharpen(c, scale) }
	}

	private func applyFit()
	{
		switch TVWebController.fit
		{
		case .fixed: if useTransform { viewDidLayoutSubviews() } else { fixLayout() }
		case .transform: viewDidLayoutSubviews()
		case .x2: break // сторінка сама збільшує себе (tv.js, __anyplayTvScale)
		case .zoom:
			web.scrollView.minimumZoomScale = 0.5
			web.scrollView.maximumZoomScale = 4
			web.scrollView.setZoomScale(view.bounds.width / 960, animated: false)
		case .css:
			_ = evalNow("document.documentElement.style.zoom='\(view.bounds.width / 960)';'ok'")
		}
	}

	/** Жести самого веб-перегляду (дотик, прокрутка) вимикаємо: усе керування йде через tv.js */
	private func quietWebGestures()
	{
		func walk(_ v: UIView)
		{
			for g in v.gestureRecognizers ?? [] { g.isEnabled = false }
			for c in v.subviews { walk(c) }
		}
		walk(web)
	}

	private var lastOk = Date.distantPast

	@objc private func selectTap()
	{
		guard Date().timeIntervalSince(lastOk) > 0.35 else { return }
		lastOk = Date()
		key("ok")
	}

	/** Під грою чи іншим екраном сторінку не малюємо: головний потік вільний для гри (журнал падіння 23.12: під час гри
	 *  головний потік верстав сторінку) */
	override func viewWillAppear(_ animated: Bool)
	{
		super.viewWillAppear(animated)
		web?.isHidden = false
	}

	override func viewDidDisappear(_ animated: Bool)
	{
		super.viewDidDisappear(animated)
		if presentedViewController != nil { web?.isHidden = true }
	}

	override func viewDidAppear(_ animated: Bool)
	{
		super.viewDidAppear(animated)
		becomeFirstResponder()
		hookPads()
		NotificationCenter.default.addObserver(self, selector: #selector(hookPads), name: .GCControllerDidConnect, object: nil)
	}

	/** L1/R1 геймпада — попередня/наступна вкладка (лише поки ця сторінка на екрані, не в грі) */
	@objc private func hookPads()
	{
		for c in GCController.controllers()
		{
			guard let g = c.extendedGamepad else { continue }
			g.leftShoulder.pressedChangedHandler = { [weak self] _, _, down in if down { DispatchQueue.main.async { self?.padTab("prevTab") } } }
			g.rightShoulder.pressedChangedHandler = { [weak self] _, _, down in if down { DispatchQueue.main.async { self?.padTab("nextTab") } } }
		}
	}

	private func padTab(_ n: String)
	{
		guard view.window != nil, presentedViewController == nil, !isBeingDismissed else { return }
		key(n)
	}

	/** ⏯ на пульті: на карті — віддалити. На сторінці програми нічого: випадкові натискання перемикали вкладки (23.12) */
	@objc private func playPause() { if isMap { mapKey("out") } }


	func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

	override var canBecomeFirstResponder: Bool { true }

	// ── пульт і геймпад ──
	/** «Назад» на головній, коли в сторінці нічого закривати: віддаємо системі (вона згортає програму, як заведено на Apple TV) */
	private var menuToSystem = false

	override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?)
	{
		var rest = Set<UIPress>()
		for p in presses
		{
			switch p.type
			{
			case .upArrow: key("up")
			case .downArrow: key("down")
			case .leftArrow: key("left")
			case .rightArrow: key("right")
			case .select:
				if Date().timeIntervalSince(lastOk) > 0.35 { lastOk = Date(); key("ok") }
			case .menu:
				menuToSystem = false
				if !back() { menuToSystem = true; rest.insert(p) }
			default: rest.insert(p)
			}
		}
		if !rest.isEmpty { super.pressesBegan(rest, with: event) }
	}

	override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?)
	{
		// стрілки, OK і «Назад» ми обробили самі: системі віддаємо лише «Назад» на головній
		let mine: [UIPress.PressType] = [.upArrow, .downArrow, .leftArrow, .rightArrow, .select, .menu]
		let rest = presses.filter { !mine.contains($0.type) || ($0.type == .menu && menuToSystem) }
		if !rest.isEmpty { super.pressesEnded(Set(rest), with: event) }
	}

	override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?)
	{
		let mine: [UIPress.PressType] = [.upArrow, .downArrow, .leftArrow, .rightArrow, .select, .menu]
		let rest = presses.filter { !mine.contains($0.type) || ($0.type == .menu && menuToSystem) }
		if !rest.isEmpty { super.pressesCancelled(Set(rest), with: event) }
	}

	@objc private func swipe(_ g: UISwipeGestureRecognizer) { if let n = g.name { key(n) } }

	private func key(_ n: String)
	{
		if isMap { mapKey(n); return }
		eval("window.__anyplayTvKey && window.__anyplayTvKey(\(jsQuote(n)))")
	}

	/** Одразу виконати JS і отримати відповідь (FakeWebKit виконує лише пізніше, а «Назад» треба вирішити зараз) */
	private func evalNow(_ js: String) -> String?
	{
		let sel = NSSelectorFromString("stringByEvaluatingJavaScriptFromString:")
		for v in web.subviews where v.responds(to: sel) { return v.perform(sel, with: js)?.takeUnretainedValue() as? String }
		return nil
	}

	/** «Назад»: спершу сторінка (вікно, вкладка). Інакше сторінку сервера закриваємо, а на головній — false (системі) */
	private func back() -> Bool
	{
		if !isMap, evalNow("(window.__anyplayTvKey && window.__anyplayTvKey('back') === true) ? '1' : '0'") == "1" { return true }
		if case .app(let page) = kind, page == "home" { return false }
		close()
		return true
	}

	func close()
	{
		// 23.12: після карти програма якось зникла без журналу падіння (схоже, забракло пам'яті): сайт карти важкий, звільняємо одразу
		if isMap { web.load(URLRequest(url: URL(string: "about:blank")!)) }
		let done = onClose
		if presentingViewController != nil { dismiss(animated: true) { done?() } } else { done?() }
	}

	// ── повідомлення від сторінки ──
	func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage)
	{
		// 196: команди лише від нашої сторінки, а не з рамки чужого сайту (карта gta6map.io)
		guard message.frameInfo.isMainFrame else { return }
		guard let m = message.body as? [String: Any], let t = m["t"] as? String else { return }
		if message.name == "anyplaytv"
		{
			if t == "input" { textInput(m["j"] as? String ?? "{}") }
			if t == "open", let u = m["u"] as? String { openLink(u) }
			return
		}
		switch t
		{
		case "req":
			let id = m["id"] as? Int ?? 0
			let method = (m["method"] as? String) == "POST" ? "POST" : "GET"
			let path = m["path"] as? String ?? ""
			guard Cloud.pagePaths.contains(where: { path.hasPrefix($0) }), !path.contains("..") else { return }
			let body = m["body"] as? String ?? ""
			Task { @MainActor in
				let (status, text) = await Cloud.requestRaw(method, path, body: body)
				self.eval("window.__anyplayResp(\(id), \(status), \(jsQuote(text)))")
			}
		case "action":
			host?.action(m["n"] as? String ?? "", m["a"] as? String ?? "")
		case "copy", "share":
			// на Apple TV немає буфера обміну: посилання — QR-кодом, текст — у вікні
			let x = m["x"] as? String ?? ""
			if let r = x.range(of: "https://[^\\s]+", options: .regularExpression) { openLink(String(x[r]), text: x) }
			else { alert(x) }
		case "open":
			if let s = m["u"] as? String { openLink(s) }
		case "mapCookies":
			let id = m["id"] as? Int ?? 0
			web.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] (all: [HTTPCookie]) in
				let list: [[String: Any]] = all.filter { TVWebController.isMapAuth($0) }.map {
					["name": $0.name, "value": $0.value, "expires": Int($0.expiresDate?.timeIntervalSince1970 ?? 0)]
				}
				self?.eval("window.__apMapCk&&window.__apMapCk(\(id), \(jsQuote(jsonText(list))))")
			}
		case "setMapCookies":
			let id = m["id"] as? Int ?? 0
			let arr = (try? JSONSerialization.jsonObject(with: Data((m["j"] as? String ?? "[]").utf8))) as? [[String: Any]] ?? []
			for c in arr.prefix(8)
			{
				let name = c["name"] as? String ?? "", value = c["value"] as? String ?? ""
				guard !value.isEmpty, !value.contains(";"), name.range(of: "^[A-Za-z0-9_.\\-]+$", options: .regularExpression) != nil,
				      name.range(of: "auth|session", options: [.regularExpression, .caseInsensitive]) != nil else { continue }
				let exp = (c["expires"] as? NSNumber)?.doubleValue ?? 0
				let props: [HTTPCookiePropertyKey: Any] = [
					.domain: "gta6map.io", .path: "/", .name: name, .value: value, .secure: "TRUE",
					.expires: Date(timeIntervalSince1970: exp > Date().timeIntervalSince1970 ? exp : Date().timeIntervalSince1970 + 7 * 86400)
				]
				if let ck = HTTPCookie(properties: props) { HTTPCookieStorage.shared.setCookie(ck) }
			}
			eval("window.__apMapCk&&window.__apMapCk(\(id), 'ok')")
		case "close":
			close()
		case "sendLog":
			Cloud.uploadLog(reason: "complaint", note: "Клієнт сам надіслав журнал (Apple TV)")
			toast(tr("Журнал надіслано, дякуємо"))
		case "watch":
			// перегляд трансляції друга потребує WebRTC, якого на Apple TV немає: відкриваємо на телефоні
			let code = String((m["c"] as? String ?? "").uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(12))
			if !code.isEmpty { openLink(Cloud.server + "/app/watch.html?r=" + code, text: tr("Трансляцію друга дивись на телефоні або комп'ютері: на Apple TV вона поки не показується.")) }
		case "page":
			// друзі й подарунки (book.html) — сторінка сервера тут же, на телевізорі
			let path = m["p"] as? String ?? ""
			if path.hasPrefix("/app/"), !path.contains("..") { present(TVWebController(.server(path), host: nil), animated: true) }
		case "psnLogin":
			alert(tr("Увійти у свій PSN можна в програмі AnyPlay на телефоні або комп'ютері (там відкривається сторінка Sony). Після входу свій PSN працює й на Apple TV."))
		case "setQuality":
			_ = Quality.select(m["c"] as? Int ?? -1)
			push()
		case "setPicture":
			if let j = m["j"] as? String, let o = (try? JSONSerialization.jsonObject(with: Data(j.utf8))) as? [String: Any] { Prefs.picture = o }
		case "setFeel":
			if let j = m["j"] as? String, var o = (try? JSONSerialization.jsonObject(with: Data(j.utf8))) as? [String: Any]
			{
				o.removeValue(forKey: "amp")
				Prefs.feel = o
			}
		case "setHud":
			Prefs.hud = m["n"] as? Int ?? 0
		default:
			break
		}
	}

	static func isMapAuth(_ c: HTTPCookie) -> Bool
	{
		let d = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
		return (d == "gta6map.io" || d.hasSuffix(".gta6map.io")) && c.name.range(of: "auth|session", options: [.regularExpression, .caseInsensitive]) != nil
	}

	// ── текст з клавіатури системи ──
	private func textInput(_ j: String)
	{
		let o = (try? JSONSerialization.jsonObject(with: Data(j.utf8))) as? [String: Any] ?? [:]
		let value = o["v"] as? String ?? "", hint = o["p"] as? String ?? "", kindName = (o["k"] as? String ?? "text").lowercased()
		let a = UIAlertController(title: hint.isEmpty ? tr("Введи текст") : hint, message: nil, preferredStyle: .alert)
		a.addTextField { f in
			f.text = value
			f.placeholder = hint
			f.isSecureTextEntry = kindName == "password"
			f.keyboardType = kindName == "email" ? .emailAddress : (kindName == "number" || kindName == "tel") ? .numberPad : .default
			f.autocapitalizationType = kindName == "email" || kindName == "password" || kindName == "url" ? .none : .sentences
		}
		a.addAction(UIAlertAction(title: tr("Скасувати"), style: .cancel))
		a.addAction(UIAlertAction(title: tr("Готово"), style: .default) { [weak self, weak a] _ in
			let t = a?.textFields?.first?.text ?? ""
			self?.eval("window.__anyplayTvSet && window.__anyplayTvSet(\(jsQuote(t)))")
		})
		present(a, animated: true)
	}

	// ── посилання: QR-код для телефона ──
	func openLink(_ s: String, text: String? = nil)
	{
		guard s.hasPrefix("https://") || s.hasPrefix("tg:") else { return }
		let tg = s.hasPrefix("tg:") || s.contains("t.me/")
		let title = tg ? tr("Відкрий у Telegram на телефоні") : tr("Відкрий на телефоні")
		present(TVLinkViewController(title: title, link: s, text: text ?? tr("Наведи камеру телефона на QR-код.")), animated: true)
	}

	func alert(_ text: String)
	{
		let a = UIAlertController(title: nil, message: text, preferredStyle: .alert)
		a.addAction(UIAlertAction(title: tr("Зрозуміло"), style: .default))
		present(a, animated: true)
	}

	// ── переходи сторінки ──
	func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void)
	{
		guard let u = action.request.url else { decisionHandler(.cancel); return }
		if u.isFileURL || u.scheme == "about" || u.scheme == "data" || u.scheme == "blob" { decisionHandler(.allow); return }
		// рамки (карта GTA VI) вантажаться самі
		if let f = action.targetFrame, !f.isMainFrame { decisionHandler(.allow); return }
		// свої сторінки сервера — тут же
		if let o = URLComponents(string: Cloud.server), u.scheme == o.scheme, u.host == o.host, u.path.hasPrefix("/app/") { decisionHandler(.allow); return }
		// карта: сторінки самого сайту карти — тут же
		if isMap, u.scheme == "https", let h = u.host, h == "gta6map.io" || h.hasSuffix(".gta6map.io") { decisionHandler(.allow); return }
		decisionHandler(.cancel)
		openLink(u.absoluteString)
	}

	func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!)
	{
		// стан міг змінитись, поки сторінка вантажилась
		if isApp, let h = host { pushHome(h.info()) }
		quietWebGestures()
		applyFit()
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.quietWebGestures(); self?.applyFit() }
		if let t = demoTab, !t.isEmpty
		{
			demoTab = nil
			// «ok»: перевірка натискання (вибрана кнопка «Грати» → вікно «Підключи геймпад»)
			if t == "ok" { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.selectTap() } }
			// «k-right-down-…»: натиснути ці кнопки пульта по черзі (знімок вибраної картки, перемикання вкладок)
			else if t.hasPrefix("k-")
			{
				for (i, k) in t.dropFirst(2).split(separator: "-").enumerated()
				{
					// на карті сайт вантажиться довше: перша кнопка за 8 с, далі через 1,5 с
					let at = isMap ? 8 + Double(i) * 1.5 : 3 + Double(i) * 0.7
					DispatchQueue.main.asyncAfter(deadline: .now() + at) { [weak self] in
						guard let s = self else { return }
						switch k { case "back": _ = s.back(); case "playpause": s.playPause(); default: s.key(String(k)) }
					}
				}
			}
			else { eval("typeof go === 'function' && go(\(jsQuote(t)))") }
		}
		if !demoShown, ProcessInfo.processInfo.arguments.contains("-demo"), TVWebController.debugLine
		{
			demoShown = true
			// знімки для перевірки: розмір сторінки в куті (чи спрацював масштаб)
			DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
				guard let s = self else { return }
				let m = (s.evalNow("innerWidth+'×'+innerHeight+' cw '+document.documentElement.clientWidth+' dpr '+devicePixelRatio+' zoom '+(document.documentElement.style.zoom||'-')+' mh560 '+matchMedia('(max-height:560px)').matches+' '+document.documentElement.lang") ?? "?")
					+ " fit \(TVWebController.fit.rawValue) zs \(s.web.scrollView.zoomScale) fix \(s.fixState)"
				let l = UILabel()
				l.text = m
				l.font = .systemFont(ofSize: 18)
				l.textColor = .yellow
				l.backgroundColor = UIColor(white: 0, alpha: 0.6)
				l.sizeToFit()
				l.frame.origin = CGPoint(x: s.view.bounds.width - l.frame.width - 10, y: s.view.bounds.height - l.frame.height - 10)
				s.view.addSubview(l)
			}
		}
	}
}

/** Свайп пульта з назвою напрямку */
private final class TVSwipe: UISwipeGestureRecognizer {}

/** WKUserContentController тримає обробник сильно: розриваємо цикл */
private final class TVWeakHandler: NSObject, WKScriptMessageHandler
{
	weak var target: TVWebController?
	init(_ t: TVWebController) { target = t }
	func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage)
	{
		target?.userContentController(uc, didReceive: message)
	}
}

/** Посилання для телефона: QR-код і пояснення */
final class TVLinkViewController: UIViewController
{
	private let titleText: String, link: String, text: String

	init(title: String, link: String, text: String)
	{
		titleText = title; self.link = link; self.text = text
		super.init(nibName: nil, bundle: nil)
		modalPresentationStyle = .overFullScreen
	}

	required init?(coder: NSCoder) { fatalError() }

	private var okButton: TVButton?

	override func viewDidLoad()
	{
		super.viewDidLoad()
		view.backgroundColor = UIColor(white: 0, alpha: 0.72)
		let card = TVCard()
		card.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(card)
		let t = UILabel()
		t.attributedText = TV.spaced(titleText.uppercased(), font: TV.display(44), color: TV.ink, kern: 2)
		t.textAlignment = .center
		t.numberOfLines = 2
		let qr = QRView(side: 440)
		qr.set(link)
		let l = UILabel()
		l.attributedText = TV.paragraph(text, size: 28, color: TV.mute, align: .center)
		l.numberOfLines = 0
		let ok = TVButton(tr("Зрозуміло"), kind: .primary) { [weak self] in self?.dismiss(animated: true) }
		okButton = ok
		for v in [t, qr, l, ok] as [UIView] { card.stack.addArrangedSubview(v) }
		card.stack.alignment = .center
		NSLayoutConstraint.activate([
			card.centerXAnchor.constraint(equalTo: view.centerXAnchor), card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
			card.widthAnchor.constraint(equalToConstant: 900),
			l.widthAnchor.constraint(equalToConstant: 760), ok.widthAnchor.constraint(equalToConstant: 380)])
	}

	override var preferredFocusEnvironments: [UIFocusEnvironment] { okButton.map { [$0] } ?? [] }
}
