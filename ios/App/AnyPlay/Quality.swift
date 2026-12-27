// AnyPlay для iPhone та iPad: якість картинки (як AnyPlayQuality.kt): «Авто» і три рівні.
// Усі iPhone та iPad з iOS 15 мають апаратний H.265, тож відео завжди H.265 (менше трафіку при тій самій якості).
import Foundation
import UIKit
import Network

struct VideoProfile
{
	let width: UInt32, height: UInt32, fps: UInt32, bitrate: UInt32
}

enum Quality
{
	static let levels: [(title: String, hint: String, w: UInt32, h: UInt32, fps: UInt32, kbps: UInt32)] = [
		(tr("Економна"), tr("540p, 30 кадрів: для слабкого або мобільного інтернету"), 960, 540, 30, 6000),
		(tr("Оптимальна"), tr("720p, 60 кадрів: підходить більшості"), 1280, 720, 60, 10000),
		(tr("Максимальна"), tr("1080p, 60 кадрів: лише через Wi-Fi, на мобільному інтернеті буде 720p"), 1920, 1080, 60, 15000)] + weakest

	// «Мінімальна» найнижча, але стоїть останньою: номери 0…2 вже збережені на телефонах і в CRM. Порядок на екрані — order
	#if os(tvOS)
	private static let weakest: [(title: String, hint: String, w: UInt32, h: UInt32, fps: UInt32, kbps: UInt32)] = []
	static let order = [0, 1, 2]
	#else
	private static let weakest: [(title: String, hint: String, w: UInt32, h: UInt32, fps: UInt32, kbps: UInt32)] = [
		(tr("Мінімальна"), tr("360p, 30 кадрів: для дуже слабкого інтернету, наприклад у дорозі"), 640, 360, 30, 2000)]
	static let order = [3, 0, 1, 2]
	#endif
	static let top = 2

	/** Наступний нижчий рівень або nil, якщо нижче нікуди */
	static func below(_ l: Int) -> Int? { order.firstIndex(of: l).flatMap { $0 > 0 ? order[$0 - 1] : nil } }

	// Інтернет зовсім слабкий: 20 хвилин граємо в «Мінімальній», а вибір людини не чіпаємо. Далі пробуємо звичайну якість знову
	private static let weakKey = "weak_net_until"
	private static let weakFor: Double = 20 * 60
	static var weak: Bool
	{
		get { order[0] == 3 && Date().timeIntervalSince1970 < d.double(forKey: weakKey) }
		set { if newValue { d.set(Date().timeIntervalSince1970 + weakFor, forKey: weakKey) } else { d.removeObject(forKey: weakKey) } }
	}

	private static let d = UserDefaults.standard

	static var auto: Bool
	{
		get { d.object(forKey: "auto_quality") as? Bool ?? true }
		set { d.set(newValue, forKey: "auto_quality"); d.removeObject(forKey: "auto_up") }
	}

	static var level: Int
	{
		// Apple TV стоїть на Wi-Fi чи кабелі й показує на великому екрані: типово «Максимальна» (1080p)
		get { (d.object(forKey: "quality_level") as? Int ?? defaultLevel).clamped(0, levels.count - 1) }
		set { d.set(newValue.clamped(0, levels.count - 1), forKey: "quality_level") }
	}

	#if os(tvOS)
	static let defaultLevel = 2
	#else
	static let defaultLevel = 1
	#endif

	static var name: String { (auto ? tr("Авто: ") : "") + levels[weak ? 3 : level].title }

	// 183: через мобільний інтернет 1080p не проходить (сервер у Варшаві, оператор ріже швидкість): там щонайбільше 720p.
	// Вибір людини не змінюється: удома через Wi-Fi знову буде «Максимальна»
	private static let monitor: NWPathMonitor = {
		let m = NWPathMonitor()
		m.pathUpdateHandler = { p in
			// роздача з телефона й режим економії теж мобільний інтернет, хоча iPad бачить їх як Wi-Fi
			let c = p.isExpensive || p.isConstrained
				|| (p.usesInterfaceType(.cellular) && !p.usesInterfaceType(.wifi) && !p.usesInterfaceType(.wiredEthernet))
			let id = p.status == .satisfied ? p.availableInterfaces.first.map { $0.name } ?? "" : ""
			Quality.lock.lock()
			Quality.cell = c
			if !id.isEmpty && id != Quality.pathId { if !Quality.pathId.isEmpty { Quality.pathChanged = Date() }; Quality.pathId = id }
			Quality.lock.unlock()
		}
		m.start(queue: DispatchQueue(label: "anyplay.net"))
		return m
	}()
	private static let lock = NSLock()
	private static var cell = false
	private static var pathId = ""
	private static var pathChanged = Date.distantPast
	/** Коли телефон востаннє перейшов в іншу мережу: старе з'єднання з приставкою після цього вже не оживе */
	static var networkChangedAt: Date { lock.lock(); defer { lock.unlock() }; return pathChanged }
	static var cellular: Bool { _ = monitor; lock.lock(); defer { lock.unlock() }; return cell }
	/** Рівень, з яким підключаємось зараз (через мобільний інтернет не вище «Оптимальної») */
	static var effectiveLevel: Int { weak ? 3 : level != 3 && cellular ? min(level, 1) : level }
	/** Номер для CRM: там «Мінімальна» показується як «Економна» з висотою 360 */
	static var statLevel: Int { effectiveLevel == 3 ? 0 : level }

	static func startWatching() { _ = monitor }

	static var profile: VideoProfile
	{
		let l = levels[effectiveLevel]
		return VideoProfile(width: l.w, height: l.h, fps: l.fps, bitrate: l.kbps)
	}

	/** Перед грою: якщо минулого разу все було стабільно, пробуємо рівень вище */
	static func prepare()
	{
		guard auto else { return }
		let now = Date().timeIntervalSince1970
		if d.bool(forKey: "auto_up") && level < top && now > d.double(forKey: "auto_no_up_until")
		{
			level += 1
			d.set(now, forKey: "auto_raised_at")
		}
		d.removeObject(forKey: "auto_up")
	}

	/** Інтернет не тягне: рівень нижче, і для «Авто», і для вибраної вручну якості. Кожен крок — нове підключення, а на
	 *  слабкому інтернеті воно довге, тож при великих втратах (loss 0…1) спускаємось одразу на «Економну» чи «Мінімальну».
	 *  Назви старого й нового рівня або nil, якщо нижче нікуди */
	static func down(loss: Double = 0) -> (from: String, to: String)?
	{
		let cur = effectiveLevel
		guard var next = below(cur) else { return nil }
		if loss > 0.35 { next = order[0] } else if loss > 0.2 && cur != 0 { next = 0 }
		let now = Date().timeIntervalSince1970
		d.removeObject(forKey: "auto_up")
		if auto && now - d.double(forKey: "auto_raised_at") < 20 * 60 { d.set(now + 3 * 86400, forKey: "auto_no_up_until") }
		if next == 3 { weak = true } else { level = next }
		return (levels[cur].title, levels[next].title)
	}

	static func good() { if auto { d.set(true, forKey: "auto_up") } }

	/** choice: -1 — «Авто», 0..3 — сталий рівень. true — змінилось */
	@discardableResult
	static func select(_ choice: Int) -> Bool
	{
		let before = (auto, level, weak)
		weak = false
		if choice < 0 { auto = true; if level == 3 { level = 0 } } else { auto = false; level = choice }
		return before != (auto, level, weak)
	}

	static var json: [String: Any]
	{
		["auto": auto, "level": weak ? 3 : level, "name": name, "weak": weak, "order": order, "levels": levels.map { ["title": $0.title, "hint": $0.hint] }]
	}
}

extension Comparable
{
	func clamped(_ lo: Self, _ hi: Self) -> Self { min(max(self, lo), hi) }
}

/** Налаштування, які на Android живуть у SharedPreferences: кольори, вібрація, статистика, кнопки */
enum Prefs
{
	static let d = UserDefaults.standard

	static var picture: [String: Any]
	{
		get { d.dictionary(forKey: "picture") ?? ["brightness": 0, "contrast": 0, "saturation": 0, "warmth": 0, "sharp": 0] }
		set { d.set(newValue, forKey: "picture") }
	}

	static var feel: [String: Any]
	{
		get { d.dictionary(forKey: "feel") ?? ["rumble": 2, "buttons": 1, "analog": false] }
		set { d.set(newValue, forKey: "feel") }
	}

	static var hud: Int
	{
		get { d.integer(forKey: "hud") }
		set { d.set(newValue.clamped(0, 2), forKey: "hud") }
	}

	/** Коли ховати екранні кнопки: -1 одразу (через 1 с), N секунд, 0 — ніколи */
	static var autoHide: Int
	{
		// 134: на iPad кнопки типово не ховаються (екран великий, а сховані кнопки там здавалися відсутніми)
		// 138: новий ключ — старий вибір «ховати одразу» на iPad ховав кнопки горизонтально, і здавалось, що їх немає
		// 145: як на телефоні — з'являються від дотику, зникають за секунду після (власник хоче так і на iPad)
		get { d.object(forKey: "autohide145") as? Int ?? -1 }
		set { d.set(newValue, forKey: "autohide145") }
	}

	static var controls: Bool
	{
		get { d.object(forKey: "controls") as? Bool ?? true }
		set { d.set(newValue, forKey: "controls") }
	}

	// 137: «Джойстик» — сховані кнопки екрана, окремі L3/R3 (типово вимкнено), розмір, прозорість поверх гри
	static var padHidden: Set<String>
	{
		get { Set(d.stringArray(forKey: "padHidden") ?? []) }
		set { d.set(Array(newValue).sorted(), forKey: "padHidden") }
	}

	static var padL3R3: Bool
	{
		get { d.bool(forKey: "padL3R3") }
		set { d.set(newValue, forKey: "padL3R3") }
	}

	static var padScale: Double
	{
		get { (d.object(forKey: "padScale") as? Double ?? 1).clamped(0.7, 1.5) }
		set { d.set(newValue, forKey: "padScale") }
	}

	/** 145: чутливість миші й трекпада (камера), як на Mac: 0,3…3 */
	static var mouseSpeed: Double
	{
		// 150: з налаштувань на сторінці («Стіки й вібрація» → «Миша й трекпад»)
		get { ((feel["mouseSpeed"] as? NSNumber)?.doubleValue ?? 1).clamped(0.3, 3) }
		set { var f = feel; f["mouseSpeed"] = newValue; feel = f }
	}

	static var padAlpha: Double
	{
		get { (d.object(forKey: "padAlpha") as? Double ?? 0.8).clamped(0.3, 1) }
		set { d.set(newValue, forKey: "padAlpha") }
	}
}
