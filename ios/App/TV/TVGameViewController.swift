// AnyPlay для Apple TV: екран гри. Те саме з'єднання, що на iPhone (Session, PlayTarget: напряму через PSN, запасний
// шлях через сервер у Варшаві, домашня мережа), відео — апаратний декодер, звук гри, геймпад з вібрацією й курками.
// GCEventViewController: поки йде гра, кнопки геймпада й пульта не керують tvOS (○ і «Назад» не викидають з програми).
// Меню AnyPlay: Create + Options на геймпаді або «Назад» на пульті Apple TV.
import UIKit
import GameController

final class TVGameViewController: GCEventViewController, SessionDelegate
{
	private var target: PlayReady
	private let admin: Bool
	private let demo: Bool
	var demoMenu = false
	private var directFromPsn = false
	private var psnFailNote = ""
	private var relayTried = false
	private var relayPsnTarget: PlayReady?
	private var viaRelay = false
	private let videoView = VideoView()
	private var session: Session?
	private let loading = TVBackground()
	private let loadingText = UILabel()
	private let spinner = UIActivityIndicatorView(style: .large)
	private let hud = UILabel()
	private var menu: TVGameMenu?
	private var timers: [Timer] = []
	private var lastSent = PadState()
	private var inputLogged = false
	private var endAt: Date?
	private var continues = false
	private var guest = false
	private var reminded = false
	private var ended = false
	private var connected = false
	private var menuCombo = false
	private var extraButtons: UInt32 = 0
	private var heldFromMenu: UInt32 = 0
	private var busyRetries = 0
	private var watchFrames: UInt64 = 0
	private var watchAt = Date()
	private var watchShown = false
	private var statPrev: (Date, UInt64, UInt64, UInt64)?
	private var lossNow: Double = 0
	private var connectedAt = Date()
	private var heavyLoss = 0
	private let startedAt = Date()
	private var backgrounded = false
	private var bgTimer: Timer?
	private var switching = false
	var onFinish: (() -> Void)?

	static weak var active: TVGameViewController?

	init(target: PlayReady, admin: Bool)
	{
		self.target = target
		self.admin = admin
		self.demo = false
		guest = target.guest
		super.init(nibName: nil, bundle: nil)
		modalPresentationStyle = .fullScreen
	}

	/** Для знімків екрана: без з'єднання */
	init(demo: Bool)
	{
		self.target = PlayReady(token: "", accountId: [], duid: "", guest: false)
		self.admin = false
		self.demo = demo
		super.init(nibName: nil, bundle: nil)
		modalPresentationStyle = .fullScreen
	}

	required init?(coder: NSCoder) { fatalError() }

	override func viewDidLoad()
	{
		super.viewDidLoad()
		TVGameViewController.active = self
		Sticks.reload()
		view.backgroundColor = .black
		videoView.frame = view.bounds
		videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		view.addSubview(videoView)

		hud.font = .monospacedDigitSystemFont(ofSize: 24, weight: .medium)
		hud.textAlignment = .center
		hud.backgroundColor = TV.rgb(0x221d2e, 0.72)
		hud.layer.cornerRadius = 16
		hud.layer.masksToBounds = true
		hud.isHidden = true
		view.addSubview(hud)

		loading.frame = view.bounds
		loading.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		loadingText.textColor = TV.ink
		loadingText.font = TV.body(36, "Medium")
		loadingText.numberOfLines = 0
		loadingText.textAlignment = .center
		spinner.color = .white
		spinner.startAnimating()
		loading.addSubview(spinner)
		loading.addSubview(loadingText)
		view.addSubview(loading)
		setLoading(tr("Шукаємо приставку…"))

		// поки йде гра — усе з геймпада й пульта йде в гру, а не tvOS
		controllerUserInteractionEnabled = false
		GamepadInput.shared.start()
		GamepadInput.shared.onChange = { [weak self] _ in self?.sendController() }
		GamepadInput.shared.onMenuKey = { [weak self] in self?.toggleMenu() }
		KeyLayout.shared.startGame()
		watchRemotes()
		NotificationCenter.default.addObserver(self, selector: #selector(controllerConnected(_:)), name: .GCControllerDidConnect, object: nil)
		videoView.onNeedKeyFrame = { [weak self] in self?.session?.requestIDR() }
		NotificationCenter.default.addObserver(self, selector: #selector(background), name: UIApplication.didEnterBackgroundNotification, object: nil)
		NotificationCenter.default.addObserver(self, selector: #selector(foreground), name: UIApplication.didBecomeActiveNotification, object: nil)
		UIApplication.shared.isIdleTimerDisabled = true
		if demo
		{
			endAt = Date().addingTimeInterval(2 * 3600 + 5 * 60)
			setLoading(nil)
			videoView.backgroundColor = TV.rgb(0x1a1424)
			if demoMenu { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.showMenu() } }
			else { setLoading(tr("З'єднуємося з приставкою…")) }
			return
		}
		connect()
		timers.append(Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.heartbeat() })
		timers.append(Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() })
	}

	override func viewDidLayoutSubviews()
	{
		super.viewDidLayoutSubviews()
		let b = view.bounds
		spinner.center = CGPoint(x: b.midX, y: b.midY - 60)
		loadingText.frame = CGRect(x: 160, y: b.midY, width: b.width - 320, height: 160)
		menu?.frame = b
		layoutHud()
	}

	// ── пульт Apple TV керує приставкою (23.12: Юрій підключався, а керувати й вийти не міг) ──
	// клік по краю сенсора — стрілка (D-pad), клік у центрі — ✕, свайп — стрілка, ⏯ — ○, «Назад» — меню AnyPlay.
	@objc private func controllerConnected(_ n: Notification) { watchRemotes() }

	private var remoteButtons: UInt32 = 0
	private var remoteClickBtn: UInt32 = 0
	private var touchFirst: CGPoint?
	private var touchLast = CGPoint.zero
	private var touchClicked = false
	private var menuClosedAt = Date.distantPast
	private var remoteHinted = false

	private func watchRemotes()
	{
		for c in GCController.controllers() where c.extendedGamepad == nil
		{
			guard let m = c.microGamepad else { continue }
			m.reportsAbsoluteDpadValues = true
			m.allowsRotation = false
			m.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
				// відкриває меню; закриває його «Назад» через UIKit (pressesBegan). Той самий натиск, що закрив меню,
				// сюди теж доходить — тому кілька десятих секунди після закриття не відкриваємо знову
				guard pressed else { return }
				DispatchQueue.main.async {
					guard let s = self, s.menu == nil, Date().timeIntervalSince(s.menuClosedAt) > 0.5 else { return }
					s.showMenu()
				}
			}
			m.buttonA.pressedChangedHandler = { [weak self, weak m] _, _, pressed in
				let p = CGPoint(x: CGFloat(m?.dpad.xAxis.value ?? 0), y: CGFloat(m?.dpad.yAxis.value ?? 0))
				DispatchQueue.main.async { self?.remoteClick(pressed, at: p) }
			}
			m.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
				DispatchQueue.main.async { self?.remoteHold(Btn.moon, pressed) }
			}
			m.dpad.valueChangedHandler = { [weak self] _, x, y in
				DispatchQueue.main.async { self?.remoteTouch(CGFloat(x), CGFloat(y)) }
			}
		}
	}

	private func dirButton(_ p: CGPoint) -> UInt32?
	{
		guard max(abs(p.x), abs(p.y)) > 0.5 else { return nil }
		if abs(p.x) > abs(p.y) { return p.x > 0 ? Btn.right : Btn.left }
		return p.y > 0 ? Btn.up : Btn.down
	}

	private func remoteHold(_ b: UInt32, _ on: Bool)
	{
		guard menu == nil, connected || demo else { return }
		if on { remoteButtons |= b } else { remoteButtons &= ~b }
		sendController()
	}

	private func remoteClick(_ pressed: Bool, at p: CGPoint)
	{
		guard menu == nil else { return }
		if pressed
		{
			touchClicked = true
			remoteClickBtn = dirButton(p) ?? Btn.cross
			remoteHold(remoteClickBtn, true)
		}
		else if remoteClickBtn != 0
		{
			remoteHold(remoteClickBtn, false)
			remoteClickBtn = 0
		}
	}

	/** Свайп по сенсору (без кліку) — одне натискання стрілки в бік свайпу */
	private func remoteTouch(_ x: CGFloat, _ y: CGFloat)
	{
		let lifted = x == 0 && y == 0
		if !lifted
		{
			if touchFirst == nil { touchFirst = CGPoint(x: x, y: y); touchClicked = false }
			touchLast = CGPoint(x: x, y: y)
			return
		}
		defer { touchFirst = nil }
		guard let f = touchFirst, !touchClicked, menu == nil else { return }
		let d = CGPoint(x: touchLast.x - f.x, y: touchLast.y - f.y)
		guard max(abs(d.x), abs(d.y)) > 0.7, let b = dirButton(CGPoint(x: d.x * 2, y: d.y * 2)) else { return }
		remoteHold(b, true)
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.remoteHold(b, false) }
	}

	private func toggleMenu() { if menu != nil { closeMenu() } else { showMenu() } }

	// ── з'єднання (як на iPhone: GameViewController.connect) ──
	private static let psnFailKey = "psn_fail_at"

	private func connect()
	{
		let psnFailedRecently = Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: TVGameViewController.psnFailKey) < 30 * 60
		if target.lanAddr == nil, !relayTried, psnFailedRecently, let relay = target.relay, target.registKey.count == 16, target.morning.count == 16
		{
			relayTried = true
			relayPsnTarget = target
			viaRelay = true
			Log.add(2, tr("Підключення через проміжний сервер {0} (PSN — запасний шлях)", relay))
			target.lanAddr = relay
		}
		let s = Session(video: videoView)
		s.delegate = self
		session = s
		if switching { videoView.resetKeepImage() } else { videoView.reset() }
		connected = false
		if let err = s.create(target: target, profile: Quality.profile)
		{
			end(err)
			return
		}
		if target.lanAddr != nil
		{
			loadingText.text = viaRelay ? tr("Підключаємось до приставки через сервер AnyPlay…")
				: directFromPsn ? tr("Підключаємось до приставки напряму через інтернет…") : tr("Підключаємось до приставки…")
			if s.start() != 0 { end(tr("Не вдалося почати гру. Спробуй ще раз.")) }
			return
		}
		let duid = target.duid
		DispatchQueue.global(qos: .userInitiated).async {
			let watch = Timer(timeInterval: 0.5, repeats: true) { [weak self, weak s] _ in
				guard let st = s?.psnStep else { return }
				let text = [tr("Шукаємо приставку…"), tr("Перевіряємо з'єднання…"), tr("Зв'язуємося з PSN…"), tr("Готуємо з'єднання…"), tr("Чекаємо приставку…"), tr("З'єднуємося з приставкою…"), tr("Запускаємо гру…")][min(max(st, 0), 6)]
				self?.loadingText.text = text
			}
			DispatchQueue.main.async { RunLoop.main.add(watch, forMode: .common) }
			let r = s.psnConnect(duid: duid)
			DispatchQueue.main.async {
				watch.invalidate()
				guard self.session === s, !self.ended else { return }
				if r != 0
				{
					let step = s.psnStep
					if step >= 5 { UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: TVGameViewController.psnFailKey) }
					self.psnFailNote = tr("Не вдалося з'єднатися з приставкою (крок {0}, помилка {1}). Перевір інтернет і спробуй ще раз.", step, r)
					let fallback = self.target.relay ?? (step >= 5 ? s.consoleAddr : nil)
					if !self.directFromPsn, let addr = fallback, self.target.registKey.count == 16, self.target.morning.count == 16
					{
						self.viaRelay = addr == self.target.relay
						Log.add(2, tr("PSN: «пробити» не вдалось (крок {0}, помилка {1}), пробуємо напряму на зовнішню адресу приставки", step, r))
						self.directFromPsn = true
						s.close()
						self.session = nil
						self.target.lanAddr = addr
						self.connect()
						return
					}
					self.end(self.psnFailNote)
					return
				}
				self.loadingText.text = tr("Запускаємо гру…")
				if s.start() != 0 { self.end(tr("Не вдалося почати гру. Спробуй ще раз.")) }
			}
		}
	}

	func sessionConnected()
	{
		connected = true
		connectedAt = Date(); heavyLoss = 0
		relayPsnTarget = nil
		watchAt = Date(); watchShown = false
		Log.add(2, "Apple TV: гра почалась, геймпад " + (GamepadInput.shared.connected ? "є" : "немає"))
		if switching { finishSwitch() } else { setLoading(nil) }
		if !GamepadInput.shared.connected && !remoteHinted
		{
			remoteHinted = true
			showHint(tr("Пульт: клік по краю — стрілки, у центрі — ✕, ⏯ — ○, «Назад» — меню AnyPlay").textGlyphs, long: true)
		}
		Haptics.shared.quiet = backgrounded
		Haptics.shared.resetTriggers()
		heartbeat()
	}

	func sessionQuit(reason: Int, text: String)
	{
		guard !ended else { return }
		Log.add(3, tr("Трансляція закрилась: {0} {1}", reason, text))
		if backgrounded { session?.close(); session = nil; connected = false; return }
		let why = Session.quitText(reason) + " " + text
		if why.contains("already in use") && busyRetries < 4
		{
			busyRetries += 1
			session?.close(); session = nil; connected = false
			setLoading(tr("Приставка ще закриває попередню гру. Пробуємо ще раз…"))
			DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.reconnectFresh() }
			return
		}
		if !connected, let psn = relayPsnTarget
		{
			Log.add(2, tr("Через проміжний сервер не вийшло ({0}), пробуємо через PSN", why))
			relayPsnTarget = nil
			viaRelay = false
			session?.close(); session = nil
			target = psn
			connect()
			return
		}
		if why.lowercased().contains("shutting down")
		{
			end(tr("Приставку вимкнули або перевели в режим спокою. Увімкни її і натисни «Грати» ще раз."))
			return
		}
		end(Session.quitIsError(reason)
			? tr("Приставка завершила трансляцію ({0}). Так буває, коли PS5 перезапускається або до неї підключився інший пристрій.", Session.quitText(reason))
			: tr("Трансляцію завершено."))
	}

	func sessionRumble(left: Int, right: Int) { Haptics.shared.rumble(left: left, right: right); KeyLayout.shared.noteRumble(left, right) }

	func sessionTriggers(typeL: Int, typeR: Int, data: [UInt8])
	{
		KeyLayout.shared.noteTriggers(typeL, typeR, data)
		if Prefs.feel["adaptive"] as? Bool ?? true { Haptics.shared.triggerEffects(typeL: typeL, typeR: typeR, data: data) }
		else { Haptics.shared.triggerEffects(typeL: 0, typeR: 0, data: []) }
	}

	private func sendController()
	{
		guard connected, let s = session else { return }
		var phys = GamepadInput.shared.state
		// Create + Options разом — меню AnyPlay; у гру ця пара не йде
		let pair = Btn.share | Btn.options
		if phys.buttons & pair == pair
		{
			if !menuCombo { menuCombo = true; DispatchQueue.main.async { self.toggleMenu() } }
		}
		else if phys.buttons & pair == 0 { menuCombo = false }
		if menuCombo { phys.buttons &= ~pair }
		if menu != nil { heldFromMenu = phys.buttons; phys = PadState() }   // меню відкрите — геймпад керує меню
		else
		{
			heldFromMenu &= phys.buttons      // кнопка, якою закрили меню, не йде в гру, поки її не відпустять
			phys.buttons &= ~heldFromMenu
		}
		phys.buttons |= extraButtons
		if menu == nil { phys.buttons |= remoteButtons }
		if phys == lastSent { return }
		lastSent = phys
		s.setController(phys)
		if !inputLogged && phys != PadState()
		{
			inputLogged = true
			Log.add(2, "Ввід: перше натискання пішло в гру (кнопки 0x" + String(phys.buttons, radix: 16) + ")")
		}
	}

	// ── сервер: час гри, кінець, статистика ──
	private func heartbeat()
	{
		guard !ended, !demo else { return }
		let stats = statsJson()
		Task { @MainActor in
			let r = await Cloud.heartbeat(streaming: true, stats: stats)
			if r.status == 401 { end(tr("Доступ скасовано адміністратором.")); return }
			guard r.ok else { return }
			if let left = r.json["left"] as? Double { endAt = Date().addingTimeInterval(left) }
			else if let left = r.json["left"] as? Int { endAt = Date().addingTimeInterval(Double(left)) }
			continues = r.json["continues"] as? Bool ?? false
			if r.json["sendLog"] as? Bool == true { Cloud.uploadLog(reason: "request", note: "Адміністратор попросив журнал (гра на Apple TV)") }
			guest = r.json["guest"] as? Bool ?? guest
			if (r.json["continue"] as? Bool) == false
			{
				let reason = r.str("reason"), text = r.str("text")
				end(!text.isEmpty ? text : reason == "kicked" ? tr("Сеанс завершив адміністратор AnyPlay.") : tr("Час твоєї броні вийшов. Дякуємо за гру!"))
			}
		}
	}

	private func statsJson() -> [String: Any]?
	{
		guard connected, let s = session else { return nil }
		let (fin, bytes, _) = s.counters()
		let p = Quality.profile
		return ["platform": "tvos", "build": Cloud.build, "input": "gamepad", "layout": "universal", "mode": "",
			"quality": Quality.level, "auto": Quality.auto, "width": p.width, "height": p.height, "codec": "h265",
			"fpsStream": 0, "fpsShown": 0, "bitrate": Double(bytes) * 8 / 1e6 / max(1, Date().timeIntervalSince(startedAt)), "loss": lossNow * 100,
			"dropped": 0, "local": false, "frames": fin]
	}

	private func lowerQualityIfLossy()
	{
		guard !backgrounded, !switching, menu == nil, Date().timeIntervalSince(connectedAt) > 8 else { heavyLoss = 0; return }
		heavyLoss = lossNow > 0.3 ? heavyLoss + 1 : 0
		guard heavyLoss >= 6, Quality.effectiveLevel > 0 else { return }
		heavyLoss = 0
		guard let (from, to) = Quality.down() else { return }
		Log.add(2, tr("Втрати {0}%: якість «{1}» → «{2}»", Int(lossNow * 100), from, to))
		showHint(tr("Інтернет не тягне якість «{0}»: перейшли на «{1}»", from, to))
		qualityChanged()
	}

	private func tick()
	{
		guard let s = session, connected else { return }
		lossNow = s.packetLoss
		lowerQualityIfLossy()
		guard session != nil, connected else { return }
		let (fin, bytes, lost) = s.counters()
		let now = Date()
		if !backgrounded
		{
			if fin != watchFrames { watchFrames = fin; watchAt = now; if watchShown { watchShown = false; setLoading(nil) } }
			else
			{
				let quiet = now.timeIntervalSince(watchAt)
				if quiet > 1.5 { Haptics.shared.stopMotors() }   // 196: зв'язок завмер посеред вібрації
				if quiet > 5 && !watchShown && menu == nil { watchShown = true; setLoading(tr("Немає картинки від приставки. Чекаємо…")) }
				if quiet > 25
				{
					end(tr("Зв'язок з приставкою зник: вона вимкнулася або пропав інтернет."))
					return
				}
			}
		}
		else { watchAt = now }
		if Prefs.hud > 0, let prev = statPrev
		{
			let dt = max(0.5, now.timeIntervalSince(prev.0))
			let fps = Int(Double(fin - prev.1) / dt)
			let mbps = Double(bytes - prev.2) * 8 / dt / 1e6
			var parts = ["\(fps) FPS", String(format: tr("%.1f Мбіт/с"), mbps), tr("{0} мс", s.rttMs), String(format: "%.1f%%", lossNow * 100)]
			if Prefs.hud == 2 { parts.append(tr("Пропущено {0}", Int(lost - prev.3))); parts.append("\(Quality.profile.height)p H.265") }
			hud.attributedText = NSAttributedString(string: parts.joined(separator: "     ").replacingOccurrences(of: ".", with: ","),
				attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.9), .font: UIFont.monospacedDigitSystemFont(ofSize: 24, weight: .medium)])
			hud.isHidden = menu != nil
			layoutHud()
		}
		else { hud.isHidden = true }
		statPrev = (now, fin, bytes, lost)
		menu?.setLeft(leftText())
		if let e = endAt, !admin, !guest, !continues
		{
			let left = e.timeIntervalSinceNow
			if left > 11 * 60 { reminded = false }
			else if left > 0 && left <= 10 * 60 && !reminded && menu == nil
			{
				reminded = true
				showHint(tr("Лишилось {0} хв. Продовжити бронювання можна в боті AnyPlay у Telegram.", Int((left + 59) / 60)), long: true)
			}
		}
	}

	private func layoutHud()
	{
		guard !hud.isHidden else { return }
		let size = hud.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: 40))
		let w = min(view.bounds.width - 160, size.width + 40)
		hud.frame = CGRect(x: (view.bounds.width - w) / 2, y: 40, width: w, height: 44)
		view.bringSubviewToFront(hud)
	}

	private var hintLabel: UILabel?

	private func showHint(_ text: String, long: Bool = false)
	{
		hintLabel?.removeFromSuperview()
		let l = UILabel()
		l.text = text
		l.font = TV.body(30, "SemiBold")
		l.textColor = .white
		l.backgroundColor = TV.rgb(0x221d2e, 0.88)
		l.layer.cornerRadius = 20
		l.layer.masksToBounds = true
		l.numberOfLines = 0
		l.textAlignment = .center
		let fit = l.sizeThatFits(CGSize(width: 1300, height: 300))
		l.frame.size = CGSize(width: fit.width + 70, height: fit.height + 36)
		l.center = CGPoint(x: view.bounds.midX, y: 110 + l.frame.height / 2)
		view.addSubview(l)
		hintLabel = l
		UIView.animate(withDuration: 0.5, delay: long ? 10 : 3, options: []) { l.alpha = 0 } completion: { _ in l.removeFromSuperview() }
	}

	private func setLoading(_ text: String?)
	{
		if let t = text
		{
			loadingText.text = t
			loading.isHidden = false
			loading.alpha = 1
			view.bringSubviewToFront(loading)
			if let m = menu { view.bringSubviewToFront(m) }
		}
		else
		{
			UIView.animate(withDuration: 0.3, animations: { self.loading.alpha = 0 }) { _ in self.loading.isHidden = true; self.loading.alpha = 1 }
		}
	}

	private func leftText() -> String
	{
		guard let e = endAt, !admin else { return admin ? tr("Власник: без обмеження часу") : "" }
		let s = max(0, Int(e.timeIntervalSinceNow))
		let h = s / 3600, m = (s % 3600) / 60
		return h > 0 ? tr("Лишилось {0} год {1} хв", h, m) : tr("Лишилось {0} хв", m)
	}

	// ── меню AnyPlay ──
	private func showMenu()
	{
		guard menu == nil, !ended else { return }
		let m = TVGameMenu(frame: view.bounds)
		m.setLeft(leftText())
		m.onAction = { [weak self] a in self?.menuAction(a) }
		m.alpha = 0
		view.addSubview(m)
		menu = m
		remoteButtons = 0; remoteClickBtn = 0
		hud.isHidden = true
		// у меню геймпад і пульт керують фокусом tvOS (стрілки, ✕ — вибрати, ○ чи «Назад» — закрити)
		controllerUserInteractionEnabled = true
		setNeedsFocusUpdate()
		updateFocusIfNeeded()
		UIView.animate(withDuration: 0.2) { m.alpha = 1 }
		sendController()
	}

	private func closeMenu()
	{
		guard let m = menu else { return }
		menu = nil
		menuClosedAt = Date()
		controllerUserInteractionEnabled = false
		UIView.animate(withDuration: 0.15, animations: { m.alpha = 0 }) { _ in m.removeFromSuperview() }
		sendController()
	}

	override var preferredFocusEnvironments: [UIFocusEnvironment]
	{
		if let m = menu { return [m] }
		return super.preferredFocusEnvironments
	}

	// «Назад» на пульті чи ○ на геймпаді, поки відкрите меню: закрити меню (інакше tvOS згорнув би програму)
	override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?)
	{
		if presses.contains(where: { $0.type == .menu })
		{
			if let m = menu, !m.back() { closeMenu() }
			return
		}
		super.pressesBegan(presses, with: event)
	}

	override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?)
	{
		if presses.contains(where: { $0.type == .menu }) { return }
		super.pressesEnded(presses, with: event)
	}

	private func menuAction(_ a: TVGameMenu.Action)
	{
		switch a
		{
		case .resume: closeMenu()
		case .quality(let v):
			if Quality.select(v) { qualityChanged() } else { closeMenu() }
		case .hud:
			Prefs.hud = (Prefs.hud + 1) % 3
			menu?.refresh()
		case .press(let b):
			closeMenu()
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
				guard let self = self else { return }
				self.extraButtons = b; self.sendController()
				DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.extraButtons = 0; self?.sendController() }
			}
		case .exit:
			closeMenu()
			finish()
		}
	}

	// ── зміна якості: нове підключення, остання картинка лишається під розмиттям ──
	private var switchView: UIVisualEffectView?

	func qualityChanged()
	{
		closeMenu()
		guard !ended else { return }
		if demo { return }
		let lan = target.lanAddr != nil
		Log.add(2, tr("Якість: {0}, плавне перепідключення", Quality.name))
		switching = true
		if switchView == nil
		{
			let v = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
			v.frame = view.bounds
			v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			let l = UILabel()
			l.text = tr("Змінюємо якість: {0}. Це займе кілька секунд…", Quality.name)
			l.textColor = .white
			l.font = TV.body(34, "Medium")
			l.textAlignment = .center
			l.frame = v.bounds
			l.autoresizingMask = [.flexibleWidth, .flexibleHeight]
			v.contentView.addSubview(l)
			view.insertSubview(v, aboveSubview: videoView)
			switchView = v
		}
		session?.close()
		session = nil
		connected = false
		DispatchQueue.main.asyncAfter(deadline: .now() + (lan ? 0.8 : 2.5)) { [weak self] in self?.reconnectFresh() }
	}

	private func finishSwitch()
	{
		switching = false
		guard let v = switchView else { setLoading(nil); return }
		switchView = nil
		setLoading(nil)
		UIView.animate(withDuration: 0.45, animations: { v.alpha = 0 }) { _ in v.removeFromSuperview() }
	}

	private func reconnectFresh()
	{
		guard !ended else { return }
		Task { @MainActor in
			let r = await Cloud.session()
			guard r.ok, r.str("state") == "play" else { end(tr("Час твоєї броні вийшов. Дякуємо за гру!")); return }
			connect()
		}
	}

	// ── фон: користувач натиснув кнопку TV або PS на пульті й пішов на головну Apple TV ──
	@objc private func background()
	{
		guard !ended, !demo else { return }
		backgrounded = true
		videoView.paused = true
		GamepadInput.shared.reset()
		sendController()
		Haptics.shared.quiet = true
		Log.add(2, tr("Програму згорнуто: з'єднання з приставкою тримаємо до 10 хв"))
		bgTimer?.invalidate()
		bgTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: false) { [weak self] _ in
			guard let self = self, self.backgrounded, !self.ended else { return }
			self.session?.close(); self.session = nil; self.connected = false
			self.setLoading(tr("Повертаємось у гру…"))
		}
	}

	@objc private func foreground()
	{
		guard !ended, backgrounded else { return }
		backgrounded = false
		Haptics.shared.quiet = false
		bgTimer?.invalidate(); bgTimer = nil
		GamepadInput.shared.reset()
		if let s = session, connected
		{
			videoView.resume()
			s.requestIDR()
			return
		}
		setLoading(tr("Повертаємось у гру…"))
		session?.close(); session = nil; connected = false
		DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.reconnectFresh() }
	}

	func terminateNow()
	{
		guard !ended else { return }
		ended = true
		timers.forEach { $0.invalidate() }
		session?.closeNow()
		session = nil
	}

	// ── кінець ──
	private func end(_ given: String)
	{
		guard !ended else { return }
		ended = true
		let text = directFromPsn && !connected && !psnFailNote.isEmpty ? psnFailNote : given
		Log.add(3, tr("Гра закінчилась: ") + text)
		Cloud.uploadLog(reason: "error", note: "Гра закінчилась (Apple TV): " + text)
		cleanup()
		let a = UIAlertController(title: nil, message: text, preferredStyle: .alert)
		a.addAction(UIAlertAction(title: tr("Зрозуміло"), style: .default) { [weak self] _ in self?.dismissGame() })
		if presentedViewController == nil { present(a, animated: true) } else { dismissGame() }
	}

	private func finish()
	{
		guard !ended else { return }
		ended = true
		cleanup()
		dismissGame()
	}

	private func cleanup()
	{
		timers.forEach { $0.invalidate() }
		timers.removeAll()
		closeMenu()
		controllerUserInteractionEnabled = true
		session?.close()
		session = nil
		Haptics.shared.stopRumble()
		Haptics.shared.quiet = false
		GamepadInput.shared.onChange = nil
		GamepadInput.shared.onMenuKey = nil
		KeyLayout.shared.stopGame()
		for c in GCController.controllers() where c.extendedGamepad == nil { c.microGamepad?.buttonMenu.pressedChangedHandler = nil }
		UIApplication.shared.isIdleTimerDisabled = false
		if !demo { Task { _ = await Cloud.heartbeat(streaming: false) } }
	}

	private func dismissGame()
	{
		dismiss(animated: true) { [onFinish] in onFinish?() }
	}
}

/** Меню під час гри: великі кнопки однакового розміру одна під одною, фокус пульта чи геймпада */
final class TVGameMenu: UIView
{
	enum Action { case resume, quality(Int), hud, press(UInt32), exit }
	var onAction: ((Action) -> Void)?
	private let panel = UIView()
	private let titleL = UILabel()
	private let leftL = UILabel()
	private let hint = UILabel()
	private let list = UIStackView()
	private var qualityOpen = false

	override init(frame: CGRect)
	{
		super.init(frame: frame)
		backgroundColor = UIColor(white: 0, alpha: 0.55)
		panel.backgroundColor = TV.rgb(0x2b2740, 0.94)
		panel.layer.cornerRadius = 36
		panel.layer.borderWidth = 2
		panel.layer.borderColor = UIColor(white: 1, alpha: 0.14).cgColor
		panel.translatesAutoresizingMaskIntoConstraints = false
		addSubview(panel)
		let col = UIStackView(arrangedSubviews: [titleL, leftL, list, hint])
		col.axis = .vertical
		col.alignment = .fill
		col.spacing = 18
		col.setCustomSpacing(44, after: leftL)
		col.setCustomSpacing(40, after: list)
		col.translatesAutoresizingMaskIntoConstraints = false
		panel.addSubview(col)
		list.axis = .vertical
		list.spacing = 20
		leftL.textAlignment = .center
		hint.numberOfLines = 0
		hint.attributedText = TV.paragraph(tr("Пульт: клік по краю — стрілки, у центрі — ✕, ⏯ — ○, «Назад» — це меню. Геймпад: Create і Options разом").textGlyphs, size: 24, color: TV.faint, align: .center)
		NSLayoutConstraint.activate([panel.centerXAnchor.constraint(equalTo: centerXAnchor), panel.centerYAnchor.constraint(equalTo: centerYAnchor),
			panel.widthAnchor.constraint(equalToConstant: 900),
			col.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 60), col.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -60),
			col.topAnchor.constraint(equalTo: panel.topAnchor, constant: 54), col.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -48)])
		refresh()
	}

	required init?(coder: NSCoder) { fatalError() }

	func setLeft(_ text: String)
	{
		leftL.attributedText = TV.spaced(text, font: TV.body(30, "Medium"), color: TV.gold, kern: 0, upper: false, align: .center)
		leftL.isHidden = text.isEmpty
	}

	/** «Назад» у підменю якості повертає до головного меню; true — оброблено */
	func back() -> Bool
	{
		guard qualityOpen else { return false }
		qualityOpen = false
		refresh(focus: 1)
		return true
	}

	/** focus: яку кнопку вибрати (nil — ту саму за порядком, що була) */
	func refresh(focus: Int? = nil)
	{
		let wasFocused = focus ?? list.arrangedSubviews.firstIndex(where: { $0.isFocused }) ?? 0
		list.arrangedSubviews.forEach { $0.removeFromSuperview() }
		var items: [TVButton] = []
		if qualityOpen
		{
			titleL.attributedText = TV.spaced(tr("Якість картинки"), font: TV.display(56), color: TV.ink, kern: 5, align: .center)
			let cur = Quality.auto ? -1 : Quality.level
			let opts: [(Int, String)] = [(-1, tr("Авто (радимо)"))] + Quality.levels.enumerated().map { ($0.offset, $0.element.title + " \($0.element.h)p") }
			for (v, name) in opts
			{
				items.append(TVButton((v == cur ? "✓ " : "") + name, kind: v == cur ? .primary : .secondary) { [weak self] in self?.onAction?(.quality(v)) })
			}
		}
		else
		{
			titleL.attributedText = TV.spaced(tr("Меню AnyPlay"), font: TV.display(56), color: TV.ink, kern: 5, align: .center)
			let hudName = [tr("вимкнено"), tr("коротко"), tr("детально")][Prefs.hud.clamped(0, 2)]
			items = [TVButton(tr("Продовжити гру"), kind: .primary) { [weak self] in self?.onAction?(.resume) },
				TVButton(Quality.auto ? tr("Якість: авто ({0})", Quality.levels[Quality.level].title.lowercased()) : tr("Якість: {0}", Quality.levels[Quality.level].title)) { [weak self] in self?.qualityOpen = true; self?.refresh(focus: (Quality.auto ? -1 : Quality.level) + 1) },
				TVButton(tr("Статистика: {0}", hudName)) { [weak self] in self?.onAction?(.hud) },
				TVButton(tr("Вийти з гри")) { [weak self] in self?.onAction?(.exit) }]
		}
		items.forEach { list.addArrangedSubview($0) }
		if !qualityOpen
		{
			// кнопки приставки, яких немає на пульті: один рядок однакових кнопок перед «Вийти з гри»
			let pads: [(String, UInt32)] = [("PS", Btn.ps), ("Options", Btn.options), ("△", Btn.pyramid), ("□", Btn.box)]
			let row = UIStackView(arrangedSubviews: pads.map { p in TVButton(p.0) { [weak self] in self?.onAction?(.press(p.1)) } })
			row.axis = .horizontal
			row.distribution = .fillEqually
			row.spacing = 18
			list.insertArrangedSubview(row, at: list.arrangedSubviews.count - 1)
		}
		focusFirst = items[min(max(0, wasFocused), items.count - 1)]
		setNeedsFocusUpdate()
		updateFocusIfNeeded()
	}

	private var focusFirst: UIView?
	override var preferredFocusEnvironments: [UIFocusEnvironment]
	{
		if let f = focusFirst { return [f] }
		return []
	}
}
