// AnyPlay 166: мова програми на iPhone/iPad. Тексти в коді — українською (tr("…")), переклади — web/i18n/<мова>.json
// (ті самі словники, що й у сторінки програми). Мова: вибір користувача → мови системи → країна → англійська.
import Foundation

enum I18n
{
	static let supported = ["uk", "en", "de", "es", "pt", "pl", "ru"]
	static let region: [String: String] = ["UA": "uk", "PL": "pl", "DE": "de", "AT": "de", "CH": "de", "LI": "de", "LU": "de",
		"ES": "es", "MX": "es", "AR": "es", "CO": "es", "CL": "es", "PE": "es", "VE": "es", "EC": "es", "UY": "es", "PY": "es", "BO": "es",
		"CR": "es", "CU": "es", "DO": "es", "GT": "es", "HN": "es", "NI": "es", "PA": "es", "SV": "es", "PR": "es",
		"PT": "pt", "BR": "pt", "AO": "pt", "MZ": "pt", "RU": "ru", "BY": "ru", "KZ": "ru", "KG": "ru"]
	private(set) static var lang = "uk"
	private static var dict: [String: String] = [:]
	private static var loaded = false

	static func detect() -> String
	{
		for tag in Locale.preferredLanguages
		{
			let code = String(tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
			if supported.contains(code) { return code }
		}
		for tag in Locale.preferredLanguages
		{
			let parts = tag.split(whereSeparator: { $0 == "-" || $0 == "_" })
			if let r = parts.last.map({ String($0).uppercased() }), let l = region[r] { return l }
		}
		if let r = Locale.current.regionCode?.uppercased(), let l = region[r] { return l }
		return "en"
	}

	static var choice: String { UserDefaults.standard.string(forKey: "anyplay_lang") ?? "auto" }

	static func ensure()
	{
		if loaded { return }
		let c = choice
		load(c != "auto" && supported.contains(c) ? c : detect())
	}

	static func setChoice(_ code: String)
	{
		let c = supported.contains(code) ? code : "auto"
		UserDefaults.standard.set(c, forKey: "anyplay_lang")
		load(c != "auto" ? c : detect())
	}

	private static func load(_ l: String)
	{
		lang = l
		dict = [:]
		if l != "uk", let url = Bundle.main.url(forResource: l, withExtension: "json", subdirectory: "web/i18n"),
		   let data = try? Data(contentsOf: url), let o = try? JSONSerialization.jsonObject(with: data) as? [String: String]
		{
			dict = o
		}
		loaded = true
	}

	static func get(_ s: String) -> String { ensure(); return dict[s] ?? s }
}

/// Переклад тексту: tr("Текст {0}", значення)
func tr(_ s: String, _ args: Any?...) -> String
{
	var t = I18n.get(s)
	for (i, v) in args.enumerated() { t = t.replacingOccurrences(of: "{\(i)}", with: v.map { "\($0)" } ?? "") }
	return t
}
