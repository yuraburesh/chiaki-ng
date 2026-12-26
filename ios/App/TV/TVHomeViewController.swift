// AnyPlay для Apple TV: головний екран. Вхід — свій екран із QR-кодом (з телефона так найпростіше). Після входу
// поверх нього відкривається та сама сторінка програми, що на телефоні (TVWebController: бронювання, оплата, баланс,
// друзі, підтримка, профіль, налаштування), а цей екран лишається запасним (немає сторінки, демо-знімки).
import UIKit
import GameController

final class TVHomeViewController: UIViewController
{
	private var state = "login"        // login, wait, play, no_console, update, other_device, offline
	private var session: [String: Any] = [:]
	private var skew = 0
	private var busy = false
	private var pairCode = "", pairShort = "", pairLink = ""
	private var pairTask: Task<Void, Never>?
	private var refreshTimer: Timer?
	private var updateBuild = 0
	private var updateCheckedAt = Date.distantPast
	private var loggedIn: Bool { !Cloud.token.isEmpty }
	private var isAdmin: Bool { session["admin"] as? Bool ?? false }
	/** сторінка програми поверх цього екрана (після входу) */
	private var web: TVWebController?
	/** «Ще один акаунт»: токен, до якого можна повернутись */
	private var addingFrom = ""
	private var homeJson = "{}"
	/** Знімки екранів для перевірки (запуск з -demo <стан>): без мережі, з вигаданими даними */
	private let demo: String? = {
		let a = ProcessInfo.processInfo.arguments
		guard let i = a.firstIndex(of: "-demo"), i + 1 < a.count else { return nil }
		return a[i + 1]
	}()

	// ── вигляд ──
	private let bg = TVBackground()
	private let brand = UILabel()
	private let brandBar = UIView()
	private let sub = UILabel()
	private let who = UILabel()
	private let left = UIStackView()
	private let kicker = UILabel()
	private let titleL = UILabel()
	private let text = UILabel()
	private let chips = UIStackView()
	private let code = UILabel()
	private let buttons = UIStackView()
	private let card = TVCard()
	private let qr = QRView(side: 420)
	private let cardTitle = UILabel()
	private let cardText = UILabel()
	private let footer = UILabel()
	private var focusTarget: UIView?
	private var buttonsW: NSLayoutConstraint?

	override func viewDidLoad()
	{
		super.viewDidLoad()
		view.backgroundColor = TV.bg1
		bg.frame = view.bounds
		bg.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		view.addSubview(bg)

		// шапка: знак AnyPlay, підпис і хто увійшов
		brandBar.backgroundColor = TV.pink
		brandBar.layer.cornerRadius = 4
		brand.attributedText = TV.spaced("AnyPlay", font: TV.display(56), color: TV.ink, kern: 8)
		sub.attributedText = TV.spaced(tr("Дистанційна оренда PlayStation 5"), font: TV.body(22, "SemiBold"), color: TV.faint, kern: 3)
		who.textAlignment = .right
		who.font = TV.body(28, "Medium")
		who.textColor = TV.mute
		for v in [brandBar, brand, sub, who] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }

		// ліва колонка: надпис, заголовок, текст, плашки, код, кнопки
		left.axis = .vertical
		left.alignment = .leading
		left.spacing = 26
		left.translatesAutoresizingMaskIntoConstraints = false
		text.numberOfLines = 0
		titleL.numberOfLines = 1
		titleL.adjustsFontSizeToFitWidth = true
		titleL.minimumScaleFactor = 0.5
		chips.axis = .horizontal
		chips.spacing = 18
		buttons.axis = .horizontal
		buttons.distribution = .fillEqually
		buttons.spacing = 36
		for v in [kicker, titleL, text, chips, code, buttons] as [UIView] { left.addArrangedSubview(v) }
		left.setCustomSpacing(14, after: kicker)
		left.setCustomSpacing(40, after: code)
		left.setCustomSpacing(44, after: chips)
		view.addSubview(left)

		// права картка: QR-код або стан геймпада
		cardTitle.textAlignment = .center
		cardText.numberOfLines = 0
		cardText.textAlignment = .center
		card.stack.addArrangedSubview(cardTitle)
		card.stack.addArrangedSubview(qr)
		card.stack.addArrangedSubview(cardText)
		card.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(card)

		footer.font = TV.body(24)
		footer.textColor = TV.faint
		footer.translatesAutoresizingMaskIntoConstraints = false
		view.addSubview(footer)

		let g = view.safeAreaLayoutGuide
		NSLayoutConstraint.activate([
			brandBar.leadingAnchor.constraint(equalTo: g.leadingAnchor), brandBar.widthAnchor.constraint(equalToConstant: 8),
			brandBar.topAnchor.constraint(equalTo: g.topAnchor, constant: 6), brandBar.heightAnchor.constraint(equalToConstant: 58),
			brand.leadingAnchor.constraint(equalTo: brandBar.trailingAnchor, constant: 18), brand.centerYAnchor.constraint(equalTo: brandBar.centerYAnchor),
			sub.leadingAnchor.constraint(equalTo: brand.leadingAnchor), sub.topAnchor.constraint(equalTo: brand.bottomAnchor, constant: 4),
			who.trailingAnchor.constraint(equalTo: g.trailingAnchor), who.centerYAnchor.constraint(equalTo: brand.centerYAnchor),
			who.leadingAnchor.constraint(greaterThanOrEqualTo: brand.trailingAnchor, constant: 40),

			left.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 10),
			left.trailingAnchor.constraint(equalTo: card.leadingAnchor, constant: -100),
			left.centerYAnchor.constraint(equalTo: g.centerYAnchor, constant: 30),
			text.widthAnchor.constraint(equalTo: left.widthAnchor),
			titleL.widthAnchor.constraint(equalTo: left.widthAnchor),

			card.trailingAnchor.constraint(equalTo: g.trailingAnchor),
			card.centerYAnchor.constraint(equalTo: g.centerYAnchor, constant: 30),
			card.widthAnchor.constraint(equalToConstant: 560),
			cardText.widthAnchor.constraint(equalTo: card.stack.widthAnchor),

			footer.leadingAnchor.constraint(equalTo: g.leadingAnchor), footer.bottomAnchor.constraint(equalTo: g.bottomAnchor),
		])

		NotificationCenter.default.addObserver(self, selector: #selector(active), name: UIApplication.didBecomeActiveNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(padsChanged), name: .GCControllerDidConnect, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(padsChanged), name: .GCControllerDidDisconnect, object: nil)
		CA.ensure()

		if let d = demo { showDemo(d); return }
		state = loggedIn ? "wait" : "login"
		render()
		if !loggedIn { login() }
	}

	override func viewDidAppear(_ animated: Bool)
	{
		super.viewDidAppear(animated)
		syncWeb()
		guard demo == nil else { return }
		active()
		refreshTimer?.invalidate()
		refreshTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
			guard let s = self, !s.gameShown else { return }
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
		guard demo == nil else { return }
		if loggedIn { Task { await refresh() } }
		checkUpdate()
	}

	@objc private func padsChanged() { if state == "play" || state == "wait" { render() } }

	override var preferredFocusEnvironments: [UIFocusEnvironment]
	{
		if let f = focusTarget { return [f] }
		return super.preferredFocusEnvironments
	}

	// ── що показати ──
	private func render()
	{
		buildInfo()
		syncWeb()
		let user = session["user"] as? String ?? ""
		who.text = loggedIn && !user.isEmpty ? user : ""
		var kick = "", title = "", body = "", chipList: [(String, UIColor)] = [], codeText = ""
		var btns: [TVButton] = []
		var cardMode = "pad"   // pad, qr-login, qr-book
		let next = session["next"] as? [String: Any]

		switch state
		{
		case "login":
			kick = addingFrom.isEmpty ? tr("Ласкаво просимо") : tr("Ще один акаунт")
			title = tr("Увійди, щоб грати")
			body = tr("1. Наведи камеру телефона на QR-код праворуч.\n2. У Telegram натисни «Старт» у боті AnyPlay.\n\nАбо надішли боту {0} ці шість цифр:", "@play_any_bot")
			codeText = pairShort.isEmpty ? "…" : formatShort(pairShort)
			cardMode = "qr-login"
			btns = [TVButton(tr("Новий код")) { [weak self] in self?.login() },
				addingFrom.isEmpty ? TVButton(tr("Мова")) { [weak self] in self?.chooseLanguage() }
					: TVButton(tr("Назад")) { [weak self] in self?.cancelAdd() }]
		case "play":
			kick = tr("Твоя гра")
			title = tr("Можна грати!")
			body = GCController.controllers().contains(where: { $0.extendedGamepad != nil }) ? ""
				: tr("Щоб грати, підключи геймпад до Apple TV (праворуч написано як).")
			chipList = playChips(next)
			btns = [TVButton("▶\u{FE0E} " + tr("Грати"), kind: .primary) { [weak self] in self?.play(takeover: false) },
				TVButton(tr("Якість")) { [weak self] in self?.chooseQuality() }, TVButton(tr("Акаунт")) { [weak self] in self?.account() }]
		case "other_device":
			kick = tr("Твоя гра")
			title = tr("Гра йде на іншому пристрої")
			body = session["canTakeover"] as? Bool == true
				? tr("Зараз ти граєш на «{0}». Натисни «Грати тут»: там гра зупиниться, а твій час не зміниться.", session["otherDevice"] as? String ?? "")
				: tr("Зараз ти граєш на «{0}». Закрий гру там (меню AnyPlay → «Вийти з гри»), і тут з'явиться «Грати».", session["otherDevice"] as? String ?? "")
			btns = session["canTakeover"] as? Bool == true
				? [TVButton(tr("Грати тут"), kind: .primary) { [weak self] in self?.play(takeover: true) }, TVButton(tr("Оновити")) { [weak self] in self?.refreshNow() }]
				: [TVButton(tr("Оновити")) { [weak self] in self?.refreshNow() }, TVButton(tr("Акаунт")) { [weak self] in self?.account() }]
		case "no_console":
			kick = tr("Технічна перерва")
			title = tr("Зараз грати не можна")
			body = tr("Приставка тимчасово недоступна: йдуть технічні роботи. Спробуй трохи пізніше, новини будуть у боті.")
			btns = [TVButton(tr("Оновити")) { [weak self] in self?.refreshNow() }, TVButton(tr("Акаунт")) { [weak self] in self?.account() }]
		case "update":
			kick = tr("Нова версія")
			title = tr("Онови програму")
			body = tr("Ця версія AnyPlay для Apple TV застаріла, з неї грати вже не можна. Постав нову версію так само, як ставив цю. Вхід збережеться.")
			btns = [TVButton(tr("Оновити")) { [weak self] in self?.refreshNow() }, TVButton(tr("Як оновити")) { [weak self] in self?.showUpdateHelp() }]
		case "offline":
			kick = tr("Немає зв'язку")
			title = tr("Сервер не відповідає")
			body = tr("Перевір інтернет на Apple TV і спробуй ще раз.")
			btns = [TVButton(tr("Спробувати ще раз"), kind: .primary) { [weak self] in self?.refreshNow() }, TVButton(tr("Акаунт")) { [weak self] in self?.account() }]
		default:   // wait
			kick = tr("Твоя гра")
			if let n = next
			{
				title = tr("Чекаємо твою бронь")
				chipList = [(tr("Бронь: {0}", span(n)), TV.gold)]
				body = tr("Кнопка «Грати» з'явиться тут сама, щойно почнеться бронь. Продовжити чи змінити бронь можна в боті.")
			}
			else
			{
				title = loggedIn ? tr("Броні поки немає") : tr("Входимо…")
				body = tr("Забронюй час у Telegram: наведи камеру телефона на QR-код праворуч. Щойно бронь почнеться, тут з'явиться «Грати».")
			}
			cardMode = next == nil ? "qr-book" : "pad"
			btns = [TVButton(tr("Оновити")) { [weak self] in self?.refreshNow() }, TVButton(tr("Якість")) { [weak self] in self?.chooseQuality() },
				TVButton(tr("Акаунт")) { [weak self] in self?.account() }]
		}

		kicker.attributedText = TV.spaced(kick, font: TV.display(30, "Medium"), color: TV.cyan, kern: 5)
		titleL.attributedText = TV.spaced(title, font: TV.display(104), color: TV.ink, kern: 3)
		text.attributedText = TV.paragraph(body)
		text.isHidden = body.isEmpty
		chips.arrangedSubviews.forEach { $0.removeFromSuperview() }
		for (c, col) in chipList { chips.addArrangedSubview(TVChip(c, color: col)) }
		chips.isHidden = chipList.isEmpty
		code.attributedText = TV.spaced(codeText, font: TV.display(110), color: TV.gold, kern: 14)
		code.isHidden = codeText.isEmpty
		// фокус лишається на тій самій за порядком кнопці (екран оновлюється раз на 20 с)
		let was = buttons.arrangedSubviews.firstIndex(where: { $0.isFocused }) ?? 0
		buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
		btns.forEach { buttons.addArrangedSubview($0) }
		left.setCustomSpacing(text.isHidden && chips.isHidden && code.isHidden ? 48 : 26, after: titleL)
		left.setCustomSpacing(chips.isHidden && code.isHidden ? 44 : 26, after: text)
		// три кнопки — на всю колонку; дві — кожна 380 (не розтягуються), усі однакової ширини
		buttonsW?.isActive = false
		buttonsW = btns.count >= 3 ? buttons.widthAnchor.constraint(equalTo: left.widthAnchor)
			: buttons.widthAnchor.constraint(equalToConstant: CGFloat(btns.count) * 380 + CGFloat(max(0, btns.count - 1)) * 36)
		buttonsW?.isActive = true

		switch cardMode
		{
		case "qr-login":
			cardTitle.attributedText = TV.spaced(tr("Вхід з телефона"), font: TV.display(34), color: TV.ink, kern: 3, align: .center)
			qr.isHidden = false
			qr.set(pairLink.isEmpty ? nil : pairLink)
			cardText.attributedText = TV.paragraph(tr("Скануй камерою телефона, де є Telegram"), size: 26, align: .center)
		case "qr-book":
			cardTitle.attributedText = TV.spaced(tr("Забронювати час"), font: TV.display(34), color: TV.ink, kern: 3, align: .center)
			qr.isHidden = false
			qr.set(Cloud.botURL + "?start=book_appletv")
			cardText.attributedText = TV.paragraph(tr("Скануй камерою телефона: відкриється бот AnyPlay"), size: 26, align: .center)
		default:
			let pad = GCController.controllers().first(where: { $0.extendedGamepad != nil })
			cardTitle.attributedText = TV.spaced(tr("Геймпад"), font: TV.display(34), color: TV.ink, kern: 3, align: .center)
			qr.isHidden = true
			if let p = pad
			{
				cardText.attributedText = TV.paragraph(tr("Підключено: {0} ✓\n\nМеню AnyPlay під час гри: кнопки Create і Options разом або «Назад» на пульті.", p.vendorName ?? tr("геймпад")), size: 28, align: .center)
			}
			else
			{
				cardText.attributedText = TV.paragraph(tr("Не підключено.\n\nНа Apple TV: Налаштування → Пульти й пристрої → Bluetooth. На DualSense затисни Create і кнопку PS, поки не заблимає світло. Підходять також DualShock 4 і Xbox."), size: 28, align: .center)
			}
		}

		let ver = tr("AnyPlay для Apple TV, збірка {0}", Cloud.build)
		footer.attributedText = updateBuild > 0
			? NSAttributedString(string: ver + "   ", attributes: [.foregroundColor: TV.faint]) + NSAttributedString(string: tr("Доступна версія {0}", updateBuild), attributes: [.foregroundColor: TV.gold])
			: NSAttributedString(string: ver)

		focusTarget = btns.isEmpty ? nil : btns[min(was, btns.count - 1)]
		if presentedViewController == nil
		{
			setNeedsFocusUpdate()
			updateFocusIfNeeded()
		}
	}

	private func playChips(_ next: [String: Any]?) -> [(String, UIColor)]
	{
		var out: [(String, UIColor)] = []
		if let n = next, let end = n["end"] as? Int, let start = n["start"] as? Int, start <= serverNow { out.append((tr("Бронь до {0}", clock(end)), TV.gold)) }
		if let c = session["console"] as? [String: Any], let psn = c["psn"] as? String, !psn.isEmpty { out.append(("PSN " + psn, TV.ink)) }
		if isAdmin { out.append((tr("Власник"), TV.cyan)) }
		return out
	}

	private var serverNow: Int { Int(Date().timeIntervalSince1970) + skew }

	private func clock(_ ts: Int) -> String
	{
		let f = DateFormatter()
		f.dateFormat = "HH:mm"
		return f.string(from: Date(timeIntervalSince1970: TimeInterval(ts - skew)))
	}

	/** «сьогодні 18:00–21:00», «завтра …» або «19.12 …» */
	private func span(_ n: [String: Any]) -> String
	{
		let s = n["start"] as? Int ?? 0, e = n["end"] as? Int ?? 0
		let d = Date(timeIntervalSince1970: TimeInterval(s - skew))
		let cal = Calendar.current
		let day: String
		if cal.isDateInToday(d) { day = tr("сьогодні") }
		else if cal.isDateInTomorrow(d) { day = tr("завтра") }
		else { let f = DateFormatter(); f.dateFormat = "dd.MM"; day = f.string(from: d) }
		return "\(day) \(clock(s))–\(clock(e))"
	}

	private func formatShort(_ s: String) -> String { s.count == 6 ? String(s.prefix(3)) + " " + String(s.suffix(3)) : s }

	// ── сервер ──
	private func refreshNow() { Task { await refresh() } }

	private func refresh() async
	{
		let tok = Cloud.token
		guard !tok.isEmpty, demo == nil else { return }
		let r = await Cloud.session()
		guard Cloud.token == tok else { return }
		if r.status == 401
		{
			logout()
			alert(tr("Доступ для цього пристрою скасовано. Увійди ще раз."))
			return
		}
		guard r.ok else { state = "offline"; render(); return }
		session = r.json
		if let now = r.json["now"] as? Int { skew = now - Int(Date().timeIntervalSince1970) }
		if r.json["sendLog"] as? Bool == true { Cloud.uploadLog(reason: "request", note: "Адміністратор попросив журнал (головний екран Apple TV)") }
		switch r.str("state")
		{
		case "play", "no_console", "update", "other_device": state = r.str("state")
		default: state = "wait"
		}
		render()
	}

	/** Вхід: сервер дає посилання для Telegram (QR-код) і шість цифр; чекаємо, поки клієнт підтвердить у боті.
	 *  Код живе кілька хвилин, тому, поки екран входу відкритий, новий код береться сам */
	private func login()
	{
		pairTask?.cancel()
		pairShort = ""; pairLink = ""; pairCode = ""
		state = "login"
		render()
		pairTask = Task { @MainActor in
			while !Task.isCancelled && state == "login"
			{
				let start = await Cloud.pairStart()
				let c = start.str("code"), link = start.str("link")
				guard start.ok, !c.isEmpty, !link.isEmpty else
				{
					pairShort = ""; pairLink = ""; render()
					try? await Task.sleep(nanoseconds: 8_000_000_000)
					continue
				}
				pairCode = c; pairShort = start.str("short"); pairLink = link
				render()
				let ttl = max(60, (start.json["ttl"] as? Int ?? 300) - 10)
				var waited = 0
				while waited < ttl
				{
					try? await Task.sleep(nanoseconds: 2_000_000_000)
					waited += 2
					if Task.isCancelled { return }
					let r = await Cloud.pairPoll(c)
					let token = r.str("token")
					if !token.isEmpty
					{
						addingFrom = ""
						Cloud.token = token
						Cloud.rememberAccount(token: token, profile: [:])
						state = "wait"
						session = [:]
						render()
						await refresh()
						return
					}
					if r.status == 404 { break }
				}
			}
		}
	}

	private func logout()
	{
		pairTask?.cancel()
		// акаунт зникає зі списку; якщо на пристрої є інші — переходимо на перший
		Cloud.forgetToken(Cloud.token)
		if let next = Cloud.accounts.first?["token"], !next.isEmpty { adoptToken(next); return }
		addingFrom = ""
		Cloud.token = ""
		session = [:]
		login()
	}

	/** Увійти з цим токеном (інший акаунт зі списку, вхід на сторінці) */
	private func adoptToken(_ t: String)
	{
		pairTask?.cancel()
		addingFrom = ""
		Cloud.token = t
		Cloud.rememberAccount(token: t, profile: [:])
		session = [:]
		state = "wait"
		render()
		refreshNow()
	}

	private func cancelAdd() { if !addingFrom.isEmpty { adoptToken(addingFrom) } }

	// ── гра ──
	private func play(takeover: Bool)
	{
		guard !busy else { return }
		if demo != nil { presentGame(TVGameViewController(demo: true)); return }
		if !GCController.controllers().contains(where: { $0.extendedGamepad != nil }) && GCKeyboard.coalesced == nil
		{
			let a = UIAlertController(title: tr("Підключи геймпад"),
				message: tr("Пультом Apple TV у гру не пограєш. Підключи DualSense, DualShock 4 або Xbox: Налаштування → Пульти й пристрої → Bluetooth."),
				preferredStyle: .alert)
			a.addAction(UIAlertAction(title: tr("Зрозуміло"), style: .cancel))
			a.addAction(UIAlertAction(title: tr("Все одно грати"), style: .default) { [weak self] _ in self?.startPlay(takeover: takeover) })
			show(a)
			return
		}
		startPlay(takeover: takeover)
	}

	private func startPlay(takeover: Bool)
	{
		busy = true
		Quality.prepare()
		Task { @MainActor in
			let r = takeover ? await Cloud.request("POST", "/api/app/session", body: ["takeover": true]) : await Cloud.session()
			var result: PlayTarget
			if !r.ok { result = .error(tr("Немає зв'язку з сервером AnyPlay. Спробуй ще раз за хвилину."), "AP-HTTP \(r.status)") }
			else if r.str("state") == "other_device"
			{
				session = r.json; state = "other_device"; busy = false; render()
				return
			}
			else if r.str("state") != "play" { result = .error(tr("Зараз грати не можна: час броні ще не настав або вже минув."), "") }
			else
			{
				let json = r.json
				result = await Task.detached { PlayTarget.find(json) }.value
			}
			busy = false
			switch result
			{
			case .ready(let t): presentGame(TVGameViewController(target: t, admin: isAdmin))
			case .error(let text, let code): alert(code.isEmpty ? text : text + tr("\n\nКод для підтримки: ") + code)
			}
		}
	}

	private func presentGame(_ g: TVGameViewController)
	{
		g.onFinish = { [weak self] in Task { await self?.refresh() } }
		show(g)
	}

	// ── вибір якості, мови, акаунт ──
	private func chooseQuality()
	{
		let a = UIAlertController(title: tr("Якість картинки"), message: tr("Для телевізора найкраще «Максимальна» (1080p) через кабель або Wi-Fi 5 ГГц."), preferredStyle: .actionSheet)
		let cur = Quality.auto ? -1 : Quality.level
		let opts: [(Int, String)] = [(-1, tr("Авто (радимо)"))] + Quality.levels.enumerated().map { ($0.offset, $0.element.title + " (" + "\($0.element.h)p" + ")") }
		for (v, name) in opts
		{
			a.addAction(UIAlertAction(title: (v == cur ? "✓ " : "") + name, style: .default) { [weak self] _ in Quality.select(v); self?.render() })
		}
		a.addAction(UIAlertAction(title: tr("Скасувати"), style: .cancel))
		show(a)
	}

	private func chooseLanguage()
	{
		let names = ["uk": "Українська", "en": "English", "pl": "Polski", "de": "Deutsch", "es": "Español", "pt": "Português", "ru": "Русский"]
		let a = UIAlertController(title: tr("Мова"), message: nil, preferredStyle: .actionSheet)
		let cur = I18n.choice
		a.addAction(UIAlertAction(title: (cur == "auto" ? "✓ " : "") + tr("Як у системі"), style: .default) { [weak self] _ in I18n.setChoice("auto"); self?.relabel() })
		for l in ["uk", "en", "pl", "de", "es", "pt", "ru"]
		{
			a.addAction(UIAlertAction(title: (cur == l ? "✓ " : "") + (names[l] ?? l), style: .default) { [weak self] _ in I18n.setChoice(l); self?.relabel() })
		}
		a.addAction(UIAlertAction(title: tr("Скасувати"), style: .cancel))
		show(a)
	}

	private func relabel()
	{
		sub.attributedText = TV.spaced(tr("Дистанційна оренда PlayStation 5"), font: TV.body(22, "SemiBold"), color: TV.faint, kern: 3)
		render()
	}

	private func account()
	{
		let name = session["user"] as? String ?? ""
		let a = UIAlertController(title: name.isEmpty ? tr("Акаунт") : name, message: nil, preferredStyle: .actionSheet)
		a.addAction(UIAlertAction(title: tr("Мова"), style: .default) { [weak self] _ in self?.chooseLanguage() })
		if updateBuild > 0 { a.addAction(UIAlertAction(title: tr("Як оновити програму"), style: .default) { [weak self] _ in self?.showUpdateHelp() }) }
		a.addAction(UIAlertAction(title: tr("Вийти з акаунта"), style: .destructive) { [weak self] _ in self?.logout() })
		a.addAction(UIAlertAction(title: tr("Скасувати"), style: .cancel))
		show(a)
	}

	private func alert(_ text: String)
	{
		let a = UIAlertController(title: nil, message: text, preferredStyle: .alert)
		a.addAction(UIAlertAction(title: tr("Зрозуміло"), style: .default))
		if !(topController is UIAlertController) { show(a) }
	}

	// ── нова збірка ──
	// Програма не може оновити себе сама (Apple дозволяє це лише App Store і TestFlight). Тож вона дізнається про нову
	// збірку з джерела, яке CI оновлює з кожною збіркою, і показує рядок «Доступна версія» та пояснення.
	static let updateSource = "https://github.com/yuraburesh/chiaki-ng/releases/download/anyplay-tvos-source/anyplay-tvos.json"

	private func checkUpdate()
	{
		guard Date().timeIntervalSince(updateCheckedAt) > 30 * 60, let url = URL(string: TVHomeViewController.updateSource) else { return }
		updateCheckedAt = Date()
		let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
		Task { @MainActor in
			guard let res = try? await URLSession.shared.data(for: req), (res.1 as? HTTPURLResponse)?.statusCode == 200,
				let o = (try? JSONSerialization.jsonObject(with: res.0)) as? [String: Any] else
			{
				updateCheckedAt = Date().addingTimeInterval(-25 * 60)
				return
			}
			let n = (o["build"] as? Int) ?? Int(o["build"] as? String ?? "") ?? 0
			let fresh = n > Cloud.build ? n : 0
			if fresh != updateBuild { updateBuild = fresh; render() }
			let key = "anyplay_update_shown"
			if fresh > 0, UserDefaults.standard.integer(forKey: key) != fresh, !gameShown, !(topController is UIAlertController), state != "login"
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
			message: tr("У тебе збірка {0}. Apple TV не дає програмам, поставленим не з App Store, оновлюватись самим.\n\nЯк оновити: на комп'ютері в тій самій Wi-Fi відкрий Sideloadly, вибери цей Apple TV, перетягни файл AnyPlay-AppleTV-{1}.ipa і натисни Start. Вхід і налаштування збережуться.", Cloud.build, n),
			preferredStyle: .alert)
		a.addAction(UIAlertAction(title: tr("Зрозуміло"), style: .default))
		show(a)
	}

	// ── знімки для перевірки ──
	private func showDemo(_ d: String)
	{
		let now = Int(Date().timeIntervalSince1970)
		let hour = 3600
		let today18 = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()).map { Int($0.timeIntervalSince1970) } ?? now + hour
		Cloud.demoToken = d == "login" ? "" : "demo"
		session = ["user": "Юрій", "console": ["psn": "play-dro_pro2"]]
		switch d
		{
		case "login": state = "login"; pairShort = "482913"; pairLink = Cloud.botURL + "?start=app_demo"
		case "wait": state = "wait"; session["next"] = ["start": today18, "end": today18 + 3 * hour]
		case "nobooking": state = "wait"
		case "play", "game", "menu": state = "play"; session["next"] = ["start": now - hour, "end": now + 2 * hour]
		case "other": state = "other_device"; session["otherDevice"] = "iPhone (27.2)"; session["canTakeover"] = true
		case let w where w.hasPrefix("map"):
			// карта GTA VI: «map:k-right-ok-out-back*3» — кнопки пульта по черзі, карту відкрити й закрити 3 рази
			state = "play"; session["next"] = ["start": now - hour, "end": now + 2 * hour]
		case let w where w.hasPrefix("web"):
			// сторінка програми: гра йде, бронь до вечора, баланс
			state = "play"; session["next"] = ["start": now - hour, "end": now + 2 * hour]
		default: state = d
		}
		render()
		if d == "game" || d == "menu"
		{
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
				let g = TVGameViewController(demo: true)
				g.demoMenu = d == "menu"
				self?.show(g, animated: false)
			}
		}
		if d.hasPrefix("map")
		{
			var steps = d.hasPrefix("map:") ? String(d.dropFirst(4)) : ""
			var times = 1
			if let star = steps.lastIndex(of: "*") { times = max(1, Int(steps[steps.index(after: star)...]) ?? 1); steps = String(steps[..<star]) }
			DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.demoMap(steps, times) }
		}
	}

	/** Знімки карти: відкрити, натиснути кнопки, після «back» відкрити знову (перевірка пам'яті) */
	private func demoMap(_ steps: String, _ left: Int)
	{
		guard left > 0, let u = URL(string: "https://gta6map.io/" + (I18n.choice == "uk" || I18n.choice == "auto" ? "ru" : I18n.choice)) else { return }
		let w = TVWebController(.map(u), host: nil)
		w.demoTab = steps
		w.onClose = { [weak self] in DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.demoMap(steps, left - 1) } }
		show(w)
	}
}

// ── сторінка програми поверх головного екрана ──
extension TVHomeViewController: TVWebHost
{
	/** Найвищий відкритий екран (нові вікна відкриваються поверх нього) */
	fileprivate var topController: UIViewController
	{
		var t: UIViewController = self
		while let p = t.presentedViewController, !p.isBeingDismissed { t = p }
		return t
	}

	fileprivate var gameShown: Bool
	{
		var t: UIViewController? = presentedViewController
		while let c = t { if c is TVGameViewController { return true }; t = c.presentedViewController }
		return false
	}

	fileprivate func show(_ vc: UIViewController, animated: Bool = true) { topController.present(vc, animated: animated) }

	/** Стан для сторінки — ті самі поля, що на iPhone, платформа «tvos» */
	fileprivate func buildInfo()
	{
		var o: [String: Any] = ["state": state, "loggedIn": loggedIn, "busy": busy, "admin": isAdmin, "skew": skew, "build": Cloud.build, "platform": "tvos",
			"user": loggedIn ? (session["user"] as? String ?? "") : "", "quality": Quality.json, "pairShort": "", "pairBot": "", "inGame": false,
			"accounts": Cloud.accountsPublic, "accountId": Cloud.currentAccountId, "adding": !addingFrom.isEmpty && !loggedIn]
		if updateBuild > 0 { o["update"] = ["build": updateBuild, "ios": true] as [String: Any] }
		var s: [String: Any] = [:]
		for k in ["next", "booking", "closed", "myPsn", "myPsnReady", "myPsnStatus", "otherDevice", "otherSeen", "canTakeover", "guest", "guestAccess", "guestWait", "guestFreeAt", "guestOther", "handoff", "handoffOffer"]
		{
			if let v = session[k] { s[k] = v }
		}
		if let c = session["console"] as? [String: Any] { s["console"] = ["psn": c["psn"] as? String ?? "", "own": c["own"] as? Bool ?? false] }
		if !isAdmin, let w = session["wallet"] { s["wallet"] = w }
		o["session"] = s
		homeJson = jsonText(o)
	}

	/** Після входу — сторінка програми; без входу (екран QR-коду) — прибираємо її */
	fileprivate func syncWeb()
	{
		let want = loggedIn && state != "login" && (demo == nil || demo!.hasPrefix("web"))
		if want
		{
			if let w = web { w.pushHome(homeJson); return }
			guard view.window != nil else { return }   // ще не на екрані: покажемо з viewDidAppear
			let w = TVWebController(.app("home"), host: self)
			if let d = demo, d.hasPrefix("web:") { w.demoTab = String(d.dropFirst(4)) }
			web = w
			show(w, animated: false)
		}
		else if let w = web
		{
			web = nil
			if w.presentingViewController != nil { w.presentingViewController?.dismiss(animated: false) }
		}
	}

	func info() -> String { homeJson }

	func action(_ name: String, _ arg: String)
	{
		switch name
		{
		case "play": play(takeover: false)
		case "takeover": if !isAdmin { play(takeover: true) }
		case "retry", "refresh", "handoffChanged": refreshNow()
		case "lang": I18n.setChoice(arg); relabel()
		case "auth":
			let o = (try? JSONSerialization.jsonObject(with: Data(arg.utf8))) as? [String: Any] ?? [:]
			if let t = o["token"] as? String, !t.isEmpty
			{
				adoptToken(t)
				if let p = o["profile"] as? [String: Any], !p.isEmpty { Cloud.rememberAccount(token: t, profile: p); render() }
				web?.toast(tr("Вхід виконано ✓"))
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
				web?.toast(tr("Акаунт: {0}", a["name"] ?? ""))
			}
		case "addAccount":
			// новий акаунт входить QR-кодом на рідному екрані; «Назад» там повертає до цього
			if loggedIn && !busy
			{
				addingFrom = Cloud.token
				Cloud.token = ""
				session = [:]
				login()
			}
		case "cancelAdd": cancelAdd()
		case "bot": web?.openLink(Cloud.botURL)
		case "update": showUpdateHelp()
		case "crm": if isAdmin { show(TVWebController(.server("/app/admin.html"), host: nil)) }
		case "gtamap":
			// карта GTA VI окремим екраном на повну роздільність (керування пультом — TVWebController.mapKey)
			if let u = URL(string: arg), u.scheme == "https", u.host == "gta6map.io" { show(TVWebController(.map(u), host: nil)) }
		case "adminState": web?.eval("window.__anyplayAdmin && window.__anyplayAdmin(\(jsQuote(jsonText(["kind": "state", "online": ""]))))")
		case "adminPsnLogin", "adminLink", "adminSharedLink":
			let kind = name == "adminPsnLogin" ? "login" : name
			let uid = ((try? JSONSerialization.jsonObject(with: Data(arg.utf8))) as? [String: Any])?["userId"] ?? 0
			web?.eval("window.__anyplayAdmin && window.__anyplayAdmin(\(jsQuote(jsonText(["kind": kind, "ok": false, "userId": uid, "text": tr("Прив'язка приставки на Apple TV не працює: зроби це з комп'ютера або телефона на Android.")]))))")
		case "logout":
			let a = UIAlertController(title: nil, message: tr("Вийти з цього акаунта на цьому пристрої?"), preferredStyle: .alert)
			a.addAction(UIAlertAction(title: tr("Скасувати"), style: .cancel))
			a.addAction(UIAlertAction(title: tr("Вийти"), style: .destructive) { [weak self] _ in self?.logout() })
			show(a)
		default: break
		}
	}
}

private func + (a: NSAttributedString, b: NSAttributedString) -> NSAttributedString
{
	let m = NSMutableAttributedString(attributedString: a)
	m.append(b)
	return m
}
