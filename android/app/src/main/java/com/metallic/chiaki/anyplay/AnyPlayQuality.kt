// AnyPlay: якість картинки — три рівні та «Авто», яке саме знижує рівень, коли інтернет не тягне.
package com.metallic.chiaki.anyplay

import android.content.Context
import android.media.MediaCodecList
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.util.Log
import com.metallic.chiaki.common.Preferences
import com.metallic.chiaki.lib.Codec
import com.metallic.chiaki.lib.ConnectVideoProfile
import org.json.JSONArray
import org.json.JSONObject

object AnyPlayQuality
{
	class Level(val title: String, val hint: String, val resolution: Preferences.Resolution, val fps: Preferences.FPS, val bitrate: Int?)

	val levels = listOf(
		Level(tr("Економна"), tr("540p, 30 кадрів: для слабкого або мобільного інтернету"), Preferences.Resolution.RES_540P, Preferences.FPS.FPS_30, null),
		Level(tr("Оптимальна"), tr("720p, 60 кадрів: підходить більшості"), Preferences.Resolution.RES_720P, Preferences.FPS.FPS_60, null),
		Level(tr("Максимальна"), tr("1080p, 60 кадрів: лише через Wi-Fi, на мобільному інтернеті буде 720p"), Preferences.Resolution.RES_1080P, Preferences.FPS.FPS_60, 15000),
		// «Мінімальна» найнижча, але стоїть останньою: номери 0…2 вже відомі серверу й CRM. Порядок на екрані — order
		Level(tr("Мінімальна"), tr("360p, 30 кадрів: для дуже слабкого інтернету, наприклад у дорозі"), Preferences.Resolution.RES_360P, Preferences.FPS.FPS_30, null))
	private val order = listOf(3, 0, 1, 2)
	private const val LOWEST = 3
	private const val TOP = 2

	private const val PREFS = "anyplay"
	private const val KEY_AUTO = "auto_quality"
	private const val KEY_UP = "auto_up"                 // минула гра була стабільною: наступного разу пробуємо рівень вище
	private const val KEY_RAISED_AT = "auto_raised_at"   // коли востаннє піднімали рівень
	private const val KEY_NO_UP_UNTIL = "auto_no_up_until"
	private const val KEY_WEAK = "weak_net_until"        // інтернет зовсім слабкий: до цього часу граємо в «Мінімальній»
	private const val WEAK_MS = 20 * 60 * 1000L
	private const val DAY = 24L * 3600 * 1000

	private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

	fun auto(context: Context) = prefs(context).getBoolean(KEY_AUTO, true)

	fun setAuto(context: Context, on: Boolean)
	{
		prefs(context).edit().putBoolean(KEY_AUTO, on).remove(KEY_UP).apply()
	}

	fun level(context: Context): Int
	{
		val p = Preferences(context)
		return when(p.resolution)
		{
			Preferences.Resolution.RES_1080P -> 2
			Preferences.Resolution.RES_720P -> 1
			Preferences.Resolution.RES_360P -> LOWEST
			else -> 0
		}
	}

	fun setLevel(context: Context, index: Int)
	{
		val q = levels[index.coerceIn(0, levels.size - 1)]
		val p = Preferences(context)
		p.resolution = q.resolution
		p.fps = q.fps
		p.bitrate = q.bitrate
	}

	fun name(context: Context): String
	{
		val title = levels[if(weak(context)) LOWEST else level(context)].title
		return if(auto(context)) tr("Авто: {0}", title) else title
	}

	/** Інтернет зовсім слабкий: 20 хвилин граємо в «Мінімальній», а вибір людини не чіпаємо. Далі пробуємо звичайну якість знову */
	fun weak(context: Context) = System.currentTimeMillis() < prefs(context).getLong(KEY_WEAK, 0)

	/** Перед грою: якщо минулого разу все було стабільно, пробуємо рівень вище */
	fun prepare(context: Context)
	{
		if(!auto(context))
			return
		val sp = prefs(context)
		val now = System.currentTimeMillis()
		val lvl = level(context).let { if(it == LOWEST) 0 else it }
		// 128: «Авто» на старих телефонах (Android 10 і старші, як Galaxy S7) не йде вище «Оптимальної»: 1080p у H.264
		// на 15 Мбіт/с їхній Wi-Fi і декодер тягнуть на межі, і за кілька хвилин картинка сиплеться. Вибрати вручну можна.
		val autoMax = if(Build.VERSION.SDK_INT < Build.VERSION_CODES.R) 1 else TOP
		if(lvl > autoMax)
		{
			setLevel(context, autoMax)
			sp.edit().remove(KEY_UP).apply()
			return
		}
		if(sp.getBoolean(KEY_UP, false) && lvl < autoMax && now > sp.getLong(KEY_NO_UP_UNTIL, 0))
		{
			setLevel(context, lvl + 1)
			sp.edit().putLong(KEY_RAISED_AT, now).apply()
		}
		else
			setLevel(context, lvl)   // вирівнюємо кадри й бітрейт під рівень
		sp.edit().remove(KEY_UP).apply()
	}

	// 183: через мобільний інтернет 1080p не проходить (оператор ріже швидкість, губляться пакети): там щонайбільше 720p.
	// Вибір людини не міняємо: через Wi-Fi знову буде «Максимальна»
	fun cellular(context: Context): Boolean
	{
		val cm = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return false
		val caps = cm.getNetworkCapabilities(cm.activeNetwork ?: return false) ?: return false
		// роздача з іншого телефона теж мобільний інтернет, хоча видно її як Wi-Fi: Android позначає її лімітованою
		if(!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED))
			return true
		return caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) && !caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
			&& !caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
	}

	/** Рівень, з яким підключаємось зараз (через мобільний інтернет не вище «Оптимальної») */
	fun effectiveLevel(context: Context): Int
	{
		if(weak(context))
			return LOWEST
		val lvl = level(context)
		return if(lvl != LOWEST && cellular(context)) minOf(lvl, 1) else lvl
	}

	/** Номер для CRM: там «Мінімальна» показується як «Економна» з висотою 360 */
	fun statLevel(context: Context): Int = if(effectiveLevel(context) == LOWEST) 0 else level(context)

	/**
	 * Інтернет не тягне: рівень нижче, і для «Авто», і для вибраної вручну якості. Кожен крок — нове підключення, а на
	 * слабкому інтернеті воно довге, тож при великих втратах (loss 0…1) спускаємось одразу на «Економну» чи «Мінімальну».
	 * Повертає назву нового рівня або null, якщо нижче нікуди.
	 */
	fun down(context: Context, loss: Double = 0.0): String?
	{
		val cur = effectiveLevel(context)
		val at = order.indexOf(cur)
		if(at <= 0)
			return null
		val next = when
		{
			loss > 0.35 -> LOWEST
			loss > 0.2 && cur != 0 -> 0
			else -> order[at - 1]
		}
		val sp = prefs(context)
		val now = System.currentTimeMillis()
		val e = sp.edit().remove(KEY_UP)
		if(auto(context) && now - sp.getLong(KEY_RAISED_AT, 0) < 20 * 60 * 1000)   // щойно підняли й одразу погано — три дні не пробуємо
			e.putLong(KEY_NO_UP_UNTIL, now + 3 * DAY)
		if(next == LOWEST)
			e.putLong(KEY_WEAK, now + WEAK_MS)
		e.apply()
		if(next != LOWEST)
			setLevel(context, next)
		return levels[next].title
	}

	/** Гра довго йшла без втрат */
	fun good(context: Context)
	{
		if(auto(context))
			prefs(context).edit().putBoolean(KEY_UP, true).apply()
	}

	// ── формат відео (AnyPlay 118) ──
	// Типово H.265 (менше трафіку при тій самій якості). Але частина телефонів не має апаратного декодера H.265
	// потрібного розміру або він на потоці PS5 не показує картинку (звук є, картинки немає). Тоді — H.264:
	// апаратний декодер H.264 є на всіх телефонах.
	private const val KEY_HEVC_BROKEN = "hevc_broken_until"
	private const val HEVC_BROKEN_MS = 14 * DAY
	@Volatile private var hevcCache: String? = null   // "WxH" → результат перевірки
	@Volatile private var hevcCacheOk = false

	/** Чи є апаратний декодер H.265 для такого розміру (програмний на 60 кадрах не встигає) */
	private fun hevcHardware(width: Int, height: Int): Boolean
	{
		val key = "${width}x$height"
		if(hevcCache == key)
			return hevcCacheOk
		var ok = false
		try
		{
			for(info in MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos)
			{
				if(info.isEncoder || info.supportedTypes.none { it.equals("video/hevc", true) })
					continue
				val name = info.name.lowercase()
				val software = if(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) info.isSoftwareOnly
					else name.startsWith("omx.google.") || name.startsWith("c2.android.")
				if(software)
					continue
				val caps = info.getCapabilitiesForType("video/hevc").videoCapabilities ?: continue
				if(caps.isSizeSupported(width, height))
				{
					ok = true
					break
				}
			}
		}
		catch(e: Exception)
		{
			ok = true   // не змогли перевірити — лишаємо як є, перевірка картинки в грі підстрахує
		}
		hevcCache = key
		hevcCacheOk = ok
		if(!ok)
			AnyPlayDiag.i(tr("Апаратного декодера H.265 для {0} немає: відео в H.264", key))
		return ok
	}

	/** Профіль відео для гри: якість з налаштувань, формат — H.265, якщо телефон його справді показує, інакше H.264 */
	fun videoProfile(context: Context): ConnectVideoProfile
	{
		val p0 = Preferences(context)
		val chosen = level(context)
		val now = effectiveLevel(context)
		val p = if(now != chosen)
		{
			AnyPlayDiag.i(if(weak(context)) tr("Слабкий інтернет: якість «{0}» замість «{1}»", levels[now].title, levels[chosen].title)
				else tr("Мобільний інтернет: якість «{0}» замість «{1}»", levels[now].title, levels[chosen].title))
			CellPrefs(levels[now].resolution, levels[now].fps, levels[now].bitrate, p0)
		}
		else CellPrefs(p0.resolution, p0.fps, p0.bitrate, p0)
		val profile = if(p.resolution == p0.resolution) p0.videoProfile
			else ConnectVideoProfile.preset(p.resolution.preset, p.fps.preset, p0.videoProfile.codec)
		if(profile.codec != Codec.CODEC_H265)
			return profile
		// 155: гравець веде трансляції — гра в H.264, бо H.265 більшість браузерів глядачів не показує
		if(liveH264(context))
		{
			val h264 = ConnectVideoProfile.preset(p.resolution.preset, p.fps.preset, Codec.CODEC_H264)
			return p.bitrate?.let { h264.copy(bitrate = it) } ?: h264
		}
		val broken = System.currentTimeMillis() < prefs(context).getLong(KEY_HEVC_BROKEN, 0)
		// 118.1: Android 10 і старші (телефони до ~2019, як Galaxy S7 з журналу власника) — H.264: їхні декодери H.265
		// на потоці PS5 1080p не встигали брати кадри («Failed to get input buffer»), а H.264 вони тягнуть упевнено
		val old = Build.VERSION.SDK_INT < Build.VERSION_CODES.R
		if(!broken && !old && hevcHardware(profile.width, profile.height))
			return profile
		val h264 = ConnectVideoProfile.preset(p.resolution.preset, p.fps.preset, Codec.CODEC_H264)
		return p.bitrate?.let { h264.copy(bitrate = it) } ?: h264
	}

	/** Налаштування для одного підключення (через мобільний чи слабкий інтернет якість нижча за вибрану) */
	private class CellPrefs(val resolution: Preferences.Resolution, val fps: Preferences.FPS, val bitrate: Int?, val base: Preferences)

	private const val KEY_LIVE_H264 = "liveH264"
	fun liveH264(context: Context): Boolean = prefs(context).getBoolean(KEY_LIVE_H264, false)
	fun setLiveH264(context: Context, on: Boolean) { prefs(context).edit().putBoolean(KEY_LIVE_H264, on).apply() }

	/** У грі з H.265 картинка так і не з'явилась (декодер не створився або не показав жодного кадру): два тижні — H.264 */
	fun hevcFailed(context: Context)
	{
		prefs(context).edit().putLong(KEY_HEVC_BROKEN, System.currentTimeMillis() + HEVC_BROKEN_MS).apply()
		AnyPlayDiag.w(tr("H.265 на цьому телефоні не показав картинку: наступні підключення в H.264"))
	}

	/** Для сторінки: {auto, level, name, order, levels: [{title, hint}]} */
	fun json(context: Context): JSONObject
	{
		val list = JSONArray()
		for(l in levels)
			list.put(JSONObject().put("title", l.title).put("hint", l.hint))
		return JSONObject().put("auto", auto(context)).put("level", if(weak(context)) LOWEST else level(context))
			.put("name", name(context)).put("weak", weak(context)).put("order", JSONArray(order)).put("levels", list)
	}

	/** Вибір на сторінці: -1 — «Авто», 0..3 — сталий рівень. true, якщо вибір справді змінився. */
	fun select(context: Context, choice: Int): Boolean
	{
		val current = if(auto(context)) -1 else level(context)
		val wasWeak = weak(context)
		if((choice == current && !wasWeak) || choice < -1 || choice >= levels.size)
			return false
		prefs(context).edit().remove(KEY_WEAK).apply()
		if(choice < 0)
		{
			setAuto(context, true)
			if(level(context) == LOWEST)
				setLevel(context, 0)
		}
		else
		{
			setAuto(context, false)
			setLevel(context, choice)
		}
		return true
	}
}
