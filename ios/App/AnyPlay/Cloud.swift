// AnyPlay для iPhone та iPad: запити до сервера AnyPlay (те саме, що AnyPlayCloud.kt на Android)
import Foundation
import AnyPlayCore
import UIKit

struct CloudResult
{
	let status: Int
	let json: [String: Any]
	var ok: Bool { status >= 200 && status < 300 }
	func str(_ k: String) -> String { json[k] as? String ?? "" }
	func obj(_ k: String) -> [String: Any]? { json[k] as? [String: Any] }
}

enum Cloud
{
	static let server = "https://34-123-25-16.sslip.io"
	static let botURL = "https://t.me/play_any_bot"
	static var build: Int { Int(Bundle.main.object(forInfoDictionaryKey: "AnyPlayBuild") as? String ?? "") ?? 1 }

	static var token: String
	{
		get { demoToken ?? UserDefaults.standard.string(forKey: "device_token") ?? "" }
		set { if demoToken != nil { demoToken = newValue } else { UserDefaults.standard.set(newValue, forKey: "device_token") } }
	}
	/** Знімки -demo: токен лише в пам'яті, справжній вхід пристрою не чіпаємо (23.12: -demo на Apple TV затер вхід Юрія) */
	static var demoToken: String?

	// ── 164: кілька акаунтів на одному пристрої (як у Steam): [{id, name, login, avatar, token}] ──
	static var accounts: [[String: String]]
	{
		get { UserDefaults.standard.array(forKey: "accounts") as? [[String: String]] ?? [] }
		set { if demoToken == nil { UserDefaults.standard.set(newValue, forKey: "accounts") } }   // демо список акаунтів не чіпає
	}

	/** Запам'ятати (або оновити) акаунт із цим токеном; той самий id двічі — лишається один */
	static func rememberAccount(token: String, profile p: [String: Any])
	{
		guard !token.isEmpty else { return }
		let str = { (k: String) -> String in
			if let v = p[k] as? String { return v }
			if let v = p[k] as? NSNumber { return v.stringValue }
			return ""
		}
		var entry: [String: String] = ["id": str("id"), "name": str("name"), "login": str("login"), "avatar": str("avatar"), "token": token]
		var out: [[String: String]] = []
		var placed = false
		for a in accounts
		{
			let same = a["token"] == token || (!(entry["id"] ?? "").isEmpty && a["id"] == entry["id"])
			if !same { out.append(a); continue }
			if placed { continue }
			if (entry["id"] ?? "").isEmpty { entry["id"] = a["id"] ?? "" }
			if (entry["name"] ?? "").isEmpty { entry["name"] = a["name"] ?? "" }
			if (entry["login"] ?? "").isEmpty { entry["login"] = a["login"] ?? "" }
			if (entry["avatar"] ?? "").isEmpty && p["avatar"] == nil { entry["avatar"] = a["avatar"] ?? "" }
			out.append(entry)
			placed = true
		}
		if !placed
		{
			if (entry["id"] ?? "").isEmpty { entry["id"] = "t\(Int(Date().timeIntervalSince1970 * 1000))" }
			out.append(entry)
		}
		accounts = out
	}

	static func forgetToken(_ t: String) { accounts = accounts.filter { $0["token"] != t } }

	/** Для сторінки: без токенів, з позначкою поточного */
	static var accountsPublic: [[String: Any]]
	{
		let cur = token
		return accounts.map { ["id": $0["id"] ?? "", "name": $0["name"] ?? "", "login": $0["login"] ?? "", "avatar": $0["avatar"] ?? "", "current": $0["token"] == cur] }
	}

	static var currentAccountId: String
	{
		let cur = token
		if cur.isEmpty { return "" }
		return accounts.first(where: { $0["token"] == cur })?["id"] ?? "t"
	}

	/** Платформа для сервера: iPhone/iPad чи Apple TV */
	static var platform: String
	{
		#if os(tvOS)
		return "tvos"
		#else
		return "ios"
		#endif
	}

	static var deviceName: String
	{
		let d = UIDevice.current
		#if os(tvOS)
		return "Apple TV (\(d.systemVersion))"
		#else
		return d.userInterfaceIdiom == .pad ? "iPad (\(d.systemVersion))" : "iPhone (\(d.systemVersion))"
		#endif
	}

	/** Запит до сервера. status 0 — немає зв'язку */
	static func request(_ method: String, _ path: String, body: [String: Any]? = nil, auth: Bool = true) async -> CloudResult
	{
		guard let url = URL(string: server + path) else { return CloudResult(status: 0, json: [:]) }
		var r = URLRequest(url: url, timeoutInterval: 15)
		r.httpMethod = method
		r.setValue("application/json", forHTTPHeaderField: "Content-Type")
		r.setValue(String(build), forHTTPHeaderField: "X-AnyPlay-Build")
		r.setValue(platform, forHTTPHeaderField: "X-AnyPlay-Platform")
		I18n.ensure(); r.setValue(I18n.lang, forHTTPHeaderField: "X-AnyPlay-Lang")   // 166: мова відповідей сервера
		if auth && !token.isEmpty { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
		if method != "GET" { r.httpBody = try? JSONSerialization.data(withJSONObject: body ?? [:]) }
		do
		{
			let (data, resp) = try await URLSession.shared.data(for: r)
			let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
			let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
			return CloudResult(status: status, json: json)
		}
		catch { return CloudResult(status: 0, json: [:]) }
	}

	/** Те саме, але тіло й відповідь — текст JSON (для сторінки) */
	static func requestRaw(_ method: String, _ path: String, body: String) async -> (Int, String)
	{
		let obj = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]
		let r = await request(method, path, body: method == "GET" ? nil : (obj ?? [:]))
		let text = (try? JSONSerialization.data(withJSONObject: r.json)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
		return (r.status, text)
	}

	static func pairStart() async -> CloudResult
	{
		await request("POST", "/api/app/pair", body: ["name": deviceName, "platform": platform, "build": build], auth: false)
	}

	static func pairPoll(_ code: String) async -> CloudResult
	{
		await request("GET", "/api/app/pair?code=" + (code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code), auth: false)
	}

	static func session() async -> CloudResult { await request("GET", "/api/app/session") }

	private static var logSentAt = Date.distantPast

	/** 136: журнал програми для підтримки (як на Android): адмін попросив (sendLog) або збій гри */
	static func uploadLog(reason: String, note: String = "")
	{
		if reason != "request" && reason != "complaint" && Date().timeIntervalSince(logSentAt) < 120 { return }
		logSentAt = Date()
		let d = UIDevice.current
		var model = utsname(); uname(&model)
		let hw = withUnsafeBytes(of: &model.machine) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
		let text = "AnyPlay \(platform == "tvos" ? "Apple TV" : "iOS") \(build), \(d.model) \(hw), iOS \(d.systemVersion)\n" + (note.isEmpty ? "" : note + "\n")
			+ tr("якість: {0}, кнопки на екрані: {1}, геймпад: {2}, клавіатура: {3}\n\n", Quality.name, Prefs.controls, GamepadInput.shared.connected, GamepadInput.shared.keyboardConnected) + Log.text()
		guard !token.isEmpty, let url = URL(string: server + "/api/app/log?reason=" + reason) else { return }
		var r = URLRequest(url: url, timeoutInterval: 30)
		r.httpMethod = "POST"
		r.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
		r.setValue(String(build), forHTTPHeaderField: "X-AnyPlay-Build")
		r.setValue(platform, forHTTPHeaderField: "X-AnyPlay-Platform")
		r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
		r.httpBody = Data(String(text.suffix(400_000)).utf8)
		URLSession.shared.dataTask(with: r).resume()
	}

	static func heartbeat(streaming: Bool, stats: [String: Any]? = nil) async -> CloudResult
	{
		var body: [String: Any] = ["streaming": streaming]
		if let s = stats { body["stats"] = s }
		return await request("POST", "/api/app/heartbeat", body: body)
	}

	/** Шляхи, які сторінка може просити від імені пристрою (як ANYPLAY_REQ_PATHS на Android) */
	static let pagePaths = ["/api/app/", "/api/miniapp/friends", "/api/live/handoff"]
}

/** Файл кореневих сертифікатів для HTTPS-запитів рідної бібліотеки до Sony (PSN) */
enum CA
{
	static var ready = false
	static func ensure()
	{
		if ready { return }
		if let path = Bundle.main.path(forResource: "cacert", ofType: "pem")
		{
			anyplay_core_set_ca_bundle(path)
			ready = true
		}
	}
}
