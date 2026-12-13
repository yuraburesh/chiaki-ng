// AnyPlay для iPhone та iPad: головний екран (як AnyPlayActivity на Android) — та сама сторінка app.html:
// вхід через Telegram, стан броні й кнопка «Грати», бронювання, оплата, баланс, друзі, якість, довідка.
import UIKit

final class HomeViewController: UIViewController, WebHost
{
	// 145: миша й трекпад у грі: iPad захоплює курсор, лише коли про це просить корінь вікна — питаємо гру
	override var childViewControllerForPointerLock: UIViewController? { presentedViewController }
	private var page: WebPage!
	private var state = "login"        // login, pairing, wait, play, no_console, update, other_device, offline
	private var session: [String: Any] = [:]
	private var busy = false
	private var skew: Int = 0
	private var pairShort = "", pairBot = "", pairLink = ""
	private var pairTask: Task<Void, Never>?
	private var refreshTimer: Timer?
	private var homeJson = "{}"
	private var loggedIn: Bool { !Cloud.token.isEmpty }
	private var addingFrom = ""   // 164: «Додати акаунт» — до якого повернутись, якщо передумав
	private var isAdmin: Bool { session["admin"] as? Bool ?? false }

	override var prefersStatusBarHidden: Bool { false }
	override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

	override func viewDidLoad()
	{
		super.viewDidLoad()
		view.backgroundColor = UIColor(red: 0x2b / 255.0, green: 0x27 / 255.0, blue: 0x40 / 255.0, alpha: 1)
		state = loggedIn ? "wait" : "login"
		render(push: false)
		page = WebPage(page: "home", transparent: false, host: self)
		page.presenter = self
		view.addSubview(page.web)
		NotificationCenter.default.addObserver(self, selector: #selector(active), name: UIApplication.didBecomeActiveNotification, object: nil)
		CA.ensure()
	}

	override func viewDidLayoutSubviews()
	{
		super.viewDidLayoutSubviews()
		// сторінка сама відступає від вирізу й панелей (safe-area у CSS)
		page.web.frame = view.bounds
	}

	override func viewDidAppear(_ animated: Bool)
	{
		super.viewDidAppear(animated)
		active()
		refreshTimer?.invalidate()
		refreshTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
			guard let s = self, s.presentedViewController == nil else { return }
			Task { await s.refresh() }
		}
	}

	override func viewWillDisappear(_ animated: Bool)
	{
		super.viewWillDisappear(animated)
		refreshTimer?.invalidate()
	}

	@objc private func active()
	{
		if loggedIn && state != "pairing" { Task { await refresh() } }
		checkUpdate()
	}

	// ── 183: нова збірка для iPhone ──
	// iOS не дає програмі, поставленій не з App Store, оновити себе саму. Тож програма лише дізнається про нову збірку
	// (джерело SideStore, яке CI оновлює з кожною збіркою), показує рядок «Доступна версія» на головній і раз на збірку
	// вікно з тим, як оновити (Sideloadly на Mac або SideStore). Вхід і налаштування при перевстановленні зберігаються.
	static let updateSource = "https://github.com/yuraburesh/chiaki-ng/releases/download/anyplay-ios-source/anyplay-sidestore.json"
	private var updateBuild = 0
	private var updateCheckedAt = Date.distantPast

	private func checkUpdate()
	{
		guard Date().timeIntervalSince(updateCheckedAt) > 30 * 60, let url = URL(string: HomeViewController.updateSource) else { return }
		updateCheckedAt = Date()
		var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
		req.httpMethod = "GET"
		Task { @MainActor in
			guard let res = try? await URLSession.shared.data(for: req), (res.1 as? HTTPURLResponse)?.statusCode == 200,
				let o = (try? JSONSerialization.jsonObject(with: res.0)) as? [String: Any],
				let app = (o["apps"] as? [[String: Any]])?.first(where: { $0["bundleIdentifier"] as? String == "com.any.play" }),
				let v = (app["versions"] as? [[String: Any]])?.first else
			{
				updateCheckedAt = Date().addingTimeInterval(-25 * 60)   // не вдалось: ще раз за 5 хв
				return
			}
			let n = Int(v["buildVersion"] as? String ?? "") ?? (v["buildVersion"] as? Int ?? 0)
			let fresh = n > Cloud.build ? n : 0
			if fresh != updateBuild { updateBuild = fresh; render() }
			if fresh > 0 { Log.add(2, tr("Оновлення: доступна збірка {0}, у нас {1}", fresh, Cloud.build)) }
			let key = "anyplay_update_shown"
			if fresh > 0, UserDefaults.standard.integer(forKey: key) != fresh, presentedViewController == nil, state != "login", state != "pairing"
			{
				UserDefaults.standard.set(fresh, forKey: key)
				showUpdateHelp()
			}
		}
	}

	private func showUpdateHelp()
	{
		let n = updateBuild > 0 ? updateBuild : Cloud.build
		let a = UIAlertController(title: tr("Вийшла нова версія AnyPlay: {0}", n),
			message: tr("У тебе збірка {0}. На iPhone програма не може оновитись сама: Apple дозволяє ставити програми не з App Store лише з комп'ютера.\n\nЯк оновити: підключи iPhone до Mac кабелем або будь з ним в одній Wi-Fi, відкрий Sideloadly, перетягни файл AnyPlay-iPhone-{1}.ipa і натисни Start. Вхід і налаштування збережуться.", Cloud.build, n),
			preferredStyle: .alert)
		a.addAction(UIAlertAction(title: tr("Зрозуміло"), style: .default))
		present(a, animated: true)
	}

	// ── стан для сторінки ──
	func info() -> String { homeJson }

	private func render(push: Bool = true)
	{
		var o: [String: Any] = ["state": state, "loggedIn": loggedIn, "busy": busy, "admin": isAdmin, "skew": skew, "build": Cloud.build, "platform": UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "ios",
			"user": loggedIn ? (session["user"] as? String ?? "") : "", "quality": Quality.json,
			"pairShort": state == "pairing" ? pairShort : "", "pairBot": pairBot, "inGame": GameViewController.parked?.isRunning == true,
			"accounts": Cloud.accountsPublic, "accountId": Cloud.currentAccountId, "adding": !addingFrom.isEmpty && !loggedIn]
		if updateBuild > 0 { o["update"] = ["build": updateBuild, "ios": true] as [String: Any] }   // 183: рядок «Доступна версія» на головній
		var s: [String: Any] = [:]
		for k in ["next", "booking", "closed", "myPsn", "myPsnReady", "myPsnStatus", "otherDevice", "otherSeen", "canTakeover", "guest", "guestAccess", "guestWait", "guestFreeAt", "guestOther", "handoff", "handoffOffer"]
		{
			if let v = session[k] { s[k] = v }
		}
		if let c = session["console"] as? [String: Any] { s["console"] = ["psn": c["psn"] as? String ?? "", "own": c["own"] as? Bool ?? false] }
		if !isAdmin, let w = session["wallet"] { s["wallet"] = w }
		o["session"] = s
		homeJson = jsonText(o)
		if push, page != nil
		{
			page.push()
			page.eval("window.__anyplayHome && window.__anyplayHome(\(jsQuote(homeJson)))")
		}
	}

	private func refresh() async
	{
		// 184: без входу (поки додають ще один акаунт чи входять уперше) сервер відповідає 401, а це не «доступ скасовано».
		// Таймер раз на 20 с кликав refresh і без токена: вікно «Ще один акаунт» закривалось, і програма поверталась на попередній акаунт
		let tok = Cloud.token
		guard !tok.isEmpty else { return }
		let r = await Cloud.session()
		guard Cloud.token == tok else { return }   // поки чекали відповідь, акаунт змінили: відповідь уже не про нього
		if r.status == 401
		{
			logout()
			toast(tr("Доступ для цього пристрою скасовано. Увійди через Telegram ще раз."))
			return
		}
		guard r.ok else
		{
			if state != "pairing" { state = "offline"; render() }
			return
		}
		session = r.json
		if let now = r.json["now"] as? Int { skew = now - Int(Date().timeIntervalSince1970) }
		if r.json["sendLog"] as? Bool == true { Cloud.uploadLog(reason: "request", note: "Адміністратор попросив журнал (головний екран)") }
		switch r.str("state")
		{
		case "play", "no_console", "update", "other_device": state = r.str("state")
		default: state = "wait"
		}
		render()
	}

	// ── команди сторінки ──
	func action(_ name: String, _ arg: String)
	{
		switch name
		{
		case "login": if state == "login" { login(openTg: true) }
		case "loginCode": if state == "login" { login(openTg: false) }
		case "openTg": if state == "pairing", let u = URL(string: pairLink) { UIApplication.shared.open(u) }
		case "lang": I18n.setChoice(arg); render()   // 166: мову вибрали на сторінці
		case "cancelLogin": pairTask?.cancel(); state = loggedIn ? "wait" : "login"; render()
		// 164: вхід без Telegram (сторінка вже отримала токен від сервера), профіль і кілька акаунтів
		case "auth":
			let o = (try? JSONSerialization.jsonObject(with: Data(arg.utf8))) as? [String: Any] ?? [:]
			if let t = o["token"] as? String, !t.isEmpty
			{
				adoptToken(t)
				if let p = o["profile"] as? [String: Any], !p.isEmpty { Cloud.rememberAccount(token: t, profile: p); render() }
				toast(tr("Вхід виконано ✓"))
			}
		case "profile":
			if loggedIn, let p = (try? JSONSerialization.jsonObject(with: Data(arg.utf8))) as? [String: Any]
			{
				Cloud.rememberAccount(token: Cloud.token, profile: p)
				render()
			}
		case "switchAccount":
			if let a = Cloud.accounts.first(where: { $0["id"] == arg }), let t = a["token"], !t.isEmpty
			{
				adoptToken(t)
				toast(tr("Акаунт: {0}", a["name"] ?? ""))
			}
		case "addAccount":
			if loggedIn && !busy
			{
				addingFrom = Cloud.token
				pairTask?.cancel()
				Cloud.token = ""
				session = [:]
				state = "login"
				render()
			}
		case "cancelAdd": if !addingFrom.isEmpty { adoptToken(addingFrom) }
		case "play": play(takeover: false)
		case "takeover": if !isAdmin { play(takeover: true) }
		case "retry", "refresh": if loggedIn && state != "pairing" { Task { await refresh() } }
		case "bot": if let u = URL(string: Cloud.botURL) { UIApplication.shared.open(u) }
		// 183: на iPhone програма не оновлює себе сама: пояснюємо, як поставити нову збірку
		case "update": showUpdateHelp()
		// 129: CRM у самій програмі (та сама сторінка, що в боті)
		case "crm": if isAdmin { present(ServerPageViewController(path: "/app/admin.html"), animated: true) }
		case "adminState": page.eval("window.__anyplayAdmin && window.__anyplayAdmin(\(jsQuote(jsonText(["kind": "state", "online": ""]))))")
		case "adminPsnLogin", "adminLink", "adminSharedLink":
			let kind = name == "adminPsnLogin" ? "login" : name
			let uid = ((try? JSONSerialization.jsonObject(with: Data(arg.utf8))) as? [String: Any])?["userId"] ?? 0
			page.eval("window.__anyplayAdmin && window.__anyplayAdmin(\(jsQuote(jsonText(["kind": kind, "ok": false, "userId": uid, "text": "Прив'язка приставки на iPhone ще не працює: зроби це з телефона на Android або з комп'ютера."]))))")
		case "psSettings": GamepadInput.openHomeButtonSettings()
		case "layout": present(PadSettingsViewController(), animated: true)   // 137: «Джойстик»
		case "logout":
			let a = UIAlertController(title: nil, message: tr("Вийти з цього акаунта на цьому пристрої?"), preferredStyle: .alert)
			a.addAction(UIAlertAction(title: tr("Скасувати"), style: .cancel))
			a.addAction(UIAlertAction(title: tr("Вийти"), style: .destructive) { [weak self] _ in self?.logout() })
			present(a, animated: true)
		case "handoffChanged": Task { await refresh() }
		default: break
		}
	}

	func qualityChanged() { render() }

	/** 164: увійти з цим токеном (новий вхід або інший акаунт зі списку) */
	private func adoptToken(_ t: String)
	{
		pairTask?.cancel()
		addingFrom = ""
		Cloud.token = t
		Cloud.rememberAccount(token: t, profile: [:])
		session = [:]
		state = "wait"
		render()
		Task { await refresh() }
	}

	private func logout()
	{
		pairTask?.cancel()
		// 164: акаунт зникає зі списку; якщо на пристрої є інші — переходимо на перший
		Cloud.forgetToken(Cloud.token)
		if let next = Cloud.accounts.first?["token"], !next.isEmpty { adoptToken(next); return }
		addingFrom = ""
		Cloud.token = ""
		session = [:]
		state = "login"
		render()
	}

	private func login(openTg: Bool)
	{
		state = "pairing"; pairShort = ""; pairBot = ""; pairLink = ""
		render()
		pairTask?.cancel()
		pairTask = Task { @MainActor in
			let start = await Cloud.pairStart()
			let code = start.str("code"), link = start.str("link")
			guard start.ok, !code.isEmpty, !link.isEmpty else
			{
				state = "login"; render()
				toast(tr("Сервер AnyPlay недоступний. Перевір інтернет і спробуй ще раз."))
				return
			}
			pairShort = start.str("short"); pairBot = start.str("bot"); pairLink = link
			render()
			if openTg || pairShort.isEmpty, let u = URL(string: link) { await UIApplication.shared.open(u) }
			for _ in 0..<150
			{
				try? await Task.sleep(nanoseconds: 2_000_000_000)
				if Task.isCancelled { return }
				let r = await Cloud.pairPoll(code)
				let token = r.str("token")
				if !token.isEmpty
				{
					adoptToken(token)
					toast(tr("Вхід виконано ✓"))
					return
				}
				if r.status == 404
				{
					state = "login"; render()
					toast(tr("Посилання для входу застаріло. Спробуй ще раз."))
					return
				}
			}
			state = "login"; render()
			toast(tr("Час на вхід вийшов. Натисни «Увійти через Telegram» ще раз."))
		}
	}

	private func play(takeover: Bool)
	{
		// 145: гра триває (вийшли на головну з меню гри) — просто повертаємось у неї
		if let g = GameViewController.parked, g.isRunning, presentedViewController == nil
		{
			present(g, animated: true) { [weak self] in g.unpark(); self?.setNeedsUpdateOfPrefersPointerLocked() }
			return
		}
		guard !busy else { return }
		busy = true
		render()
		Quality.prepare()
		Task { @MainActor in
			let r = takeover ? await Cloud.request("POST", "/api/app/session", body: ["takeover": true]) : await Cloud.session()
			var result: PlayTarget
			if !r.ok { result = .error(tr("Немає зв'язку з сервером AnyPlay. Спробуй ще раз за хвилину."), "AP-HTTP \(r.status)") }
			else if r.str("state") == "other_device"
			{
				session = r.json
				if r.json["canTakeover"] as? Bool == true
				{
					busy = false; state = "other_device"; render()
					confirm(tr("Гра вже йде на «{0}». Продовжити гру тут? Там гра зупиниться, а твій час не зміниться.", r.str("otherDevice")), yes: tr("Грати тут")) { self.play(takeover: true) }
					return
				}
				result = .error(tr("Зараз ти граєш на «{0}». Закрий гру там (меню AnyPlay → «Вийти з гри»), і тут з'явиться «Грати».", r.str("otherDevice")), "")
			}
			else if r.str("state") != "play" { result = .error(tr("Зараз грати не можна: час броні ще не настав або вже минув."), "") }
			else
			{
				let json = r.json
				result = await Task.detached { PlayTarget.find(json) }.value
			}
			busy = false
			render()
			switch result
			{
			case .ready(let t):
				let g = GameViewController(target: t, admin: isAdmin)
				g.onFinish = { [weak self] in Task { await self?.refresh() }; self?.setNeedsUpdateOfPrefersPointerLocked() }
				present(g, animated: true) { [weak self] in self?.setNeedsUpdateOfPrefersPointerLocked() }
			case .error(let text, let code):
				page.alert(code.isEmpty ? text : text + tr("\n\nКод для підтримки: ") + code)
			}
		}
	}

	private func confirm(_ text: String, yes: String, _ act: @escaping () -> Void)
	{
		let a = UIAlertController(title: nil, message: text, preferredStyle: .alert)
		a.addAction(UIAlertAction(title: tr("Скасувати"), style: .cancel))
		a.addAction(UIAlertAction(title: yes, style: .default) { _ in act() })
		present(a, animated: true)
	}

	private func toast(_ text: String)
	{
		page?.eval("typeof toast === 'function' && toast(\(jsQuote(text)))")
	}
}
