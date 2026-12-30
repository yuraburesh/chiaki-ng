// AnyPlay для iPhone, iPad та Apple TV (195): вібрація й підсвітка справжнього DualSense, як при грі на PS5.
//
// PS5 шле вібрацію DualSense не «моторами», а тактильним звуком для двох котушок (3000 Гц, стерео). Через
// Bluetooth на iOS напряму в котушки його не подати: джойстиком керує система. Тому рідна частина
// (ios/core/anyplay_haptics.h) описує кожен пакет (~10 мс): сила, пік і висота лівої та правої котушки, а тут
// це грає CoreHaptics на самому DualSense: рівне гудіння з силою, що змінюється на льоту, і короткі поштовхи на
// різкі клацання (гортання телефону в GTA VI, меню).
import CoreHaptics
import GameController

final class PadHaptics
{
	static let shared = PadHaptics()

	private let queue = DispatchQueue(label: "anyplay.padhaptics", qos: .userInteractive)

	/** Одна котушка (або весь джойстик, якщо система не дає їх окремо) */
	private final class Side
	{
		let engine: CHHapticEngine
		var player: CHHapticAdvancedPatternPlayer?
		var level: Float = 0           // згладжена сила 0..1, яку граємо зараз
		var sent: Float = -1           // останнє надіслане значення сили
		var sentSharp: Float = -2
		var envelope: Float = 0        // повільна обвідна піку — щоб помітити різке клацання
		var lastTransient: TimeInterval = 0
		init(engine: CHHapticEngine) { self.engine = engine }
	}

	private weak var controller: GCController?
	private var sides: [Side] = []      // [ліва, права] або [обидві]
	private var lastFrameAt: TimeInterval = 0
	private var idleTimer: DispatchSourceTimer?
	private var gain: Float = 1

	/** Поточний DualSense; оновлюється в головному потоці (GameController), читається в черзі вібрації */
	private var pad: GCController?

	private init()
	{
		let nc = NotificationCenter.default
		for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect, .GCControllerDidBecomeCurrent]
		{
			nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshPad() }
		}
		DispatchQueue.main.async { self.refreshPad() }
	}

	private func refreshPad()
	{
		let c = PadHaptics.dualSense()
		queue.async { self.pad = c }
	}

	// ── тактильний звук з PS5 ──

	/** Пакет з рідної частини: data — 10 байтів (mean L, mean R, peak L, peak R, перетини нуля; uint16 LE) */
	func frame(frames: Int, data: [UInt8])
	{
		guard data.count >= 10, frames > 0 else { return }
		func u16(_ i: Int) -> Float { Float(UInt16(data[2 * i]) | UInt16(data[2 * i + 1]) << 8) / 32767 }
		let mean = [u16(0), u16(1)], peak = [u16(2), u16(3)]
		let zc = Float(UInt16(data[8]) | UInt16(data[9]) << 8)
		// висота: перетини нуля обох каналів → Гц; PS5 зазвичай 40..400 Гц, вище — «дзвінкіше»
		let seconds = Float(frames) / 3000
		let hz = zc / 4 / max(seconds, 0.001)
		queue.async { self.play(mean: mean, peak: peak, hz: hz, gain: self.currentGain()) }
	}

	/** Сила з налаштування «Вібрація» (0 вимкнено … 3 сильна), як для моторів; читаємо не частіше ніж раз на 2 с */
	private var gainReadAt: TimeInterval = -10
	private func currentGain() -> Float
	{
		let now = ProcessInfo.processInfo.systemUptime
		if now - gainReadAt > 2
		{
			gainReadAt = now
			let level = (Prefs.feel["rumble"] as? Int ?? 2).clamped(0, 3)
			let gains: [Float] = [0, 0.55, 0.8, 1]
			gain = gains[level]
		}
		return gain
	}

	private func play(mean: [Float], peak: [Float], hz: Float, gain: Float)
	{
		guard gain > 0, !silent, ensureEngines() else { return }
		lastFrameAt = ProcessInfo.processInfo.systemUptime
		startIdleTimer()
		// −1..1: низьке гудіння м'якше, високе різкіше
		let sharp = ((hz - 60) / 240).clamped(0, 1) * 1.4 - 0.7
		for (i, side) in sides.enumerated()
		{
			// одна «сторона» — береться сильніша котушка
			let m = sides.count == 2 ? mean[i] : max(mean[0], mean[1])
			let p = sides.count == 2 ? peak[i] : max(peak[0], peak[1])
			// стиснення: тихі дрібниці теж відчутні, гучне не зашкалює
			let target = (sqrt(m * 2.2) * gain).clamped(0, 1)
			side.level = target > side.level ? target : side.level * 0.6 + target * 0.4
			update(side, sharp: sharp)
			// різке клацання: пік набагато вищий за звичайний рівень → короткий чіткий поштовх
			let now = ProcessInfo.processInfo.systemUptime
			if p > 0.04, p > side.envelope * 2.2 + 0.02, now - side.lastTransient > 0.03
			{
				side.lastTransient = now
				transient(side, intensity: (sqrt(p) * 1.1 * gain).clamped(0.25, 1), sharpness: (0.55 + sharp * 0.3).clamped(0, 1))
			}
			side.envelope = max(p, side.envelope * 0.8)
		}
	}

	private func update(_ side: Side, sharp: Float)
	{
		let level: Float = side.level < 0.02 ? 0 : side.level
		if level == 0
		{
			if side.player != nil { try? side.player?.stop(atTime: CHHapticTimeImmediate); side.player = nil; side.sent = -1 }
			return
		}
		if side.player == nil
		{
			let ev = CHHapticEvent(eventType: .hapticContinuous, parameters: [
				CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
				CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)], relativeTime: 0, duration: 30)
			guard let p = try? CHHapticPattern(events: [ev], parameters: []), let pl = try? side.engine.makeAdvancedPlayer(with: p) else { return }
			pl.loopEnabled = true
			try? pl.start(atTime: CHHapticTimeImmediate)
			side.player = pl
			side.sent = -1
			side.sentSharp = -2
		}
		var params: [CHHapticDynamicParameter] = []
		if abs(level - side.sent) > 0.02
		{
			params.append(CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: level, relativeTime: 0))
			side.sent = level
		}
		if abs(sharp - side.sentSharp) > 0.08
		{
			params.append(CHHapticDynamicParameter(parameterID: .hapticSharpnessControl, value: sharp, relativeTime: 0))
			side.sentSharp = sharp
		}
		if !params.isEmpty { try? side.player?.sendParameters(params, atTime: CHHapticTimeImmediate) }
	}

	private func transient(_ side: Side, intensity: Float, sharpness: Float)
	{
		let ev = CHHapticEvent(eventType: .hapticTransient, parameters: [
			CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
			CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)], relativeTime: 0)
		if let p = try? CHHapticPattern(events: [ev], parameters: []), let pl = try? side.engine.makePlayer(with: p)
		{
			try? pl.start(atTime: CHHapticTimeImmediate)
		}
	}

	/** PS5 не шле тишу: якщо пакетів немає, плавно гасимо гудіння */
	private func startIdleTimer()
	{
		guard idleTimer == nil else { return }
		let t = DispatchSource.makeTimerSource(queue: queue)
		t.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20))
		t.setEventHandler { [weak self] in
			guard let self = self else { return }
			let idle = ProcessInfo.processInfo.systemUptime - self.lastFrameAt
			guard idle > 0.06 else { return }   // пакети йдуть кожні ~10 мс, але мережа їх буває затримує
			var any = false
			for side in self.sides
			{
				side.level *= 0.5
				side.envelope *= 0.5
				self.update(side, sharp: side.sentSharp > -2 ? side.sentSharp : 0)
				any = any || side.player != nil
			}
			if !any && idle > 0.5 { self.idleTimer?.cancel(); self.idleTimer = nil }
		}
		idleTimer = t
		t.resume()
	}

	/** Рушії CoreHaptics на поточному DualSense: окремо ліва й права котушка, якщо система їх дає */
	private func ensureEngines() -> Bool
	{
		guard let c = pad else { stopEngines(); return false }
		if c === controller && !sides.isEmpty { return true }
		stopEngines()
		guard let h = c.haptics else { return false }
		var made: [Side] = []
		if h.supportedLocalities.contains(.leftHandle) && h.supportedLocalities.contains(.rightHandle),
		   let l = h.createEngine(withLocality: .leftHandle), let r = h.createEngine(withLocality: .rightHandle)
		{
			made = [Side(engine: l), Side(engine: r)]
		}
		else if let e = h.createEngine(withLocality: .default)
		{
			made = [Side(engine: e)]
		}
		for s in made
		{
			s.engine.playsHapticsOnly = true
			s.engine.isAutoShutdownEnabled = false
			s.engine.resetHandler = { [weak self, weak s] in
				self?.queue.async { try? s?.engine.start(); s?.player = nil; s?.sent = -1 }
			}
			s.engine.stoppedHandler = { [weak self, weak s] _ in self?.queue.async { s?.player = nil; s?.sent = -1 } }
			try? s.engine.start()
		}
		sides = made
		controller = c
		Log.add(4, "[anyplay-haptics] DualSense: тактильний звук через CoreHaptics, котушок \(made.count == 2 ? "дві окремо" : "разом")")
		return !sides.isEmpty
	}

	private func stopEngines()
	{
		for s in sides { try? s.player?.stop(atTime: CHHapticTimeImmediate); s.engine.stop() }
		sides = []
		controller = nil
	}

	/** 196: людина вийшла з гри на головну чи згорнула програму: пакети з приставки йдуть далі, але не граємо їх */
	var quiet = false { didSet { let q = quiet; queue.async { self.silent = q } } }
	private var silent = false          // те саме, для черги вібрації

	func stop()
	{
		queue.async { self.idleTimer?.cancel(); self.idleTimer = nil; self.stopEngines() }
	}

	/** Чи грає зараз тактильний звук (тоді «моторна» вібрація на джойстик не потрібна) */
	var active: Bool { ProcessInfo.processInfo.systemUptime - lastFrameAt < 0.3 }

	// ── підсвітка ──

	/** Колір підсвітки від гри — на всі під'єднані DualSense (на iPad ним керує GCDeviceLight) */
	func light(_ rgb: [UInt8])
	{
		guard rgb.count >= 3 else { return }
		let color = GCColor(red: Float(rgb[0]) / 255, green: Float(rgb[1]) / 255, blue: Float(rgb[2]) / 255)
		DispatchQueue.main.async {
			for c in GCController.controllers() where c.extendedGamepad is GCDualSenseGamepad
			{
				c.light?.color = color
			}
		}
	}

	/** Справжній DualSense, яким зараз грають */
	static func dualSense() -> GCController?
	{
		if let c = GCController.current, c.extendedGamepad is GCDualSenseGamepad { return c }
		return GCController.controllers().first { $0.extendedGamepad is GCDualSenseGamepad }
	}
}
