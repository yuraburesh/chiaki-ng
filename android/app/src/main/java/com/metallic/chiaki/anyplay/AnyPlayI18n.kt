// AnyPlay 166: мова програми на телефоні. Тексти в коді — українською (tr("…")), переклади — assets/anyplay/i18n/<мова>.json
// (ті самі словники, що й у сторінки програми). Мова: вибір користувача → мова телефона → країна → англійська.
package com.metallic.chiaki.anyplay

import android.content.Context
import android.os.LocaleList
import org.json.JSONObject
import java.util.Locale

object AnyPlayI18n
{
	val SUPPORTED = listOf("uk", "en", "de", "es", "pt", "pl", "ru")
	private val REGION = mapOf("UA" to "uk", "PL" to "pl", "DE" to "de", "AT" to "de", "CH" to "de", "LI" to "de", "LU" to "de",
		"ES" to "es", "MX" to "es", "AR" to "es", "CO" to "es", "CL" to "es", "PE" to "es", "VE" to "es", "EC" to "es", "UY" to "es",
		"PY" to "es", "BO" to "es", "CR" to "es", "CU" to "es", "DO" to "es", "GT" to "es", "HN" to "es", "NI" to "es", "PA" to "es",
		"SV" to "es", "PR" to "es", "PT" to "pt", "BR" to "pt", "AO" to "pt", "MZ" to "pt", "RU" to "ru", "BY" to "ru", "KZ" to "ru", "KG" to "ru")
	@Volatile var lang = "uk"; private set
	@Volatile private var dict: Map<String, String> = emptyMap()
	@Volatile private var loaded = false

	fun detect(): String
	{
		val locales = LocaleList.getDefault()
		for(i in 0 until locales.size())
			locales[i].language.lowercase().let { if(it in SUPPORTED) return it }
		for(i in 0 until locales.size())
			REGION[locales[i].country.uppercase()]?.let { return it }
		return REGION[Locale.getDefault().country.uppercase()] ?: "en"
	}

	fun choice(context: Context): String =
		context.getSharedPreferences("anyplay", Context.MODE_PRIVATE).getString("lang", "auto") ?: "auto"

	/** Викликати на старті кожного екрана (дешево: словник читається один раз) */
	fun init(context: Context)
	{
		if(loaded)
			return
		val c = choice(context)
		load(context, if(c != "auto" && c in SUPPORTED) c else detect())
	}

	fun setChoice(context: Context, code: String)
	{
		val c = if(code in SUPPORTED) code else "auto"
		context.getSharedPreferences("anyplay", Context.MODE_PRIVATE).edit().putString("lang", c).apply()
		load(context, if(c != "auto") c else detect())
	}

	private fun load(context: Context, l: String)
	{
		lang = l
		dict = if(l == "uk") emptyMap() else try {
			val o = JSONObject(context.assets.open("anyplay/i18n/$l.json").bufferedReader().use { it.readText() })
			val m = HashMap<String, String>(o.length() * 2)
			for(k in o.keys())
				o.optString(k).takeIf { it.isNotEmpty() }?.let { m[k] = it }
			m
		} catch(e: Exception) { emptyMap() }
		loaded = true
	}

	fun get(s: String): String = dict[s] ?: s
}

/** Переклад тексту: tr("Текст {0}", значення) */
fun tr(s: String, vararg a: Any?): String
{
	var t = AnyPlayI18n.get(s)
	a.forEachIndexed { i, v -> t = t.replace("{$i}", v?.toString() ?: "") }
	return t
}
