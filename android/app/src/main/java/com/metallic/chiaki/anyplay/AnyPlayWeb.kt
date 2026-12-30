// AnyPlay: сторінка програми (assets/anyplay/app.html) — головний екран з вкладками, бронювання, баланс, продовження,
// «Мій PSN», якість, довідка й меню під час гри. Сторінка ходить на сервер через цю програму (міст AnyPlay);
// тут же вікно входу в PSN на сайті Sony.
package com.metallic.chiaki.anyplay

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Dialog
import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import java.io.ByteArrayInputStream
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import com.metallic.chiaki.R
import com.metallic.chiaki.touchcontrols.ButtonHaptics
import org.json.JSONArray
import org.json.JSONObject
import java.security.SecureRandom
import java.util.concurrent.Executors

private val anyplayIo = Executors.newCachedThreadPool()

const val ANYPLAY_PAGE = "file:///android_asset/anyplay/app.html"

/** Чи підключено справжній геймпад (Bluetooth чи кабель) */
fun hasGamepad(): Boolean = android.view.InputDevice.getDeviceIds().any { id ->
	val d = android.view.InputDevice.getDevice(id)
	d != null && !d.isVirtual && (d.sources and android.view.InputDevice.SOURCE_GAMEPAD == android.view.InputDevice.SOURCE_GAMEPAD ||
		d.sources and android.view.InputDevice.SOURCE_JOYSTICK == android.view.InputDevice.SOURCE_JOYSTICK)
}

/** Що сторінка програми може питати в сервера через міст (з токеном пристрою) */
private const val MAP_ORIGIN = "https://gta6map.io"

/** 195: реклама сайту карти (Google AdSense: на весь екран, смуга внизу) не завантажується зовсім.
 *  Той самий список у gui/src/anyplaycloud.cpp (ПК), WebPage.swift (iPhone) і control.js (запасний варіант). */
private val AD_HOSTS = listOf(
	"googlesyndication.com", "doubleclick.net", "googleadservices.com", "googletagservices.com",
	"adtrafficquality.google", "fundingchoicesmessages.google.com", "adservice.google.com",
	"amazon-adsystem.com", "adnxs.com", "criteo.com", "criteo.net", "taboola.com", "outbrain.com",
	"pubmatic.com", "rubiconproject.com", "openx.net", "casalemedia.com", "moatads.com", "media.net",
	"ezoic.net", "ezojs.com", "gumgum.com", "33across.com", "sharethrough.com", "teads.tv", "yieldmo.com",
	"adsrvr.org", "smartadserver.com", "id5-sync.com", "quantserve.com", "scorecardresearch.com")

fun isAdHost(host: String?): Boolean
{
	val h = host?.lowercase() ?: return false
	return AD_HOSTS.any { h == it || h.endsWith(".$it") }
}
private val MAP_AUTH = Regex("auth|session", RegexOption.IGNORE_CASE)
private val ANYPLAY_REQ_PATHS = arrayOf("/api/app/", "/api/miniapp/friends", "/api/live/handoff")

private fun openExternal(context: Context, url: String)
{
	try
	{
		context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
	}
	catch(e: ActivityNotFoundException)
	{
		Toast.makeText(context, tr("Не вдалося відкрити посилання"), Toast.LENGTH_LONG).show()
	}
}

/** Хто показує сторінку (головний екран чи гра): дає їй дані й виконує її команди */
interface AnyPlayHost
{
	/** JSON зі станом для сторінки. Викликається не з головного потоку. */
	fun info(): String

	/** Команда сторінки (вхід, гра, вихід тощо). Уже в головному потоці. */
	fun action(name: String, arg: String)

	/** На сторінці змінили якість картинки. Уже в головному потоці. */
	fun qualityChanged() {}

	/** На сторінці змінили кольори картинки (Зображення). Уже в головному потоці. */
	fun pictureChanged() {}
}

/** 172: у рамку з сайтом карти gta6map.io (меню гри, рамка з ім'ям anyplay|мова|сервер) додаємо скрипт керування
 *  з сервера AnyPlay: кнопка мови, автопереклад українською, кнопки джойстика. Сам сайт не змінюється. */
const val MAP_LOADER = "(function(){try{if(location.hostname!=='gta6map.io'||window.__anyplayLoad)return;var n=String(window.name||'').split('|');if(n[0]!=='anyplay'||!/^https:\\/\\/[^\\/]+\$/.test(n[2]||''))return;window.__anyplayLoad=1;var lang=(n[1]||'uk').replace(/[^a-zA-Z-]/g,''),go=function(){var s=document.createElement('script');s.src=n[2]+'/app/gta6map/control.js?lang='+lang+'&host=mobile&api='+encodeURIComponent(n[2])+'&v='+Math.floor(Date.now()/36e5);(document.head||document.documentElement).appendChild(s)};if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',go);else go()}catch(e){}})();"

/** WebView для сторінки AnyPlay; будь-яке стороннє посилання відкривається в браузері */
@SuppressLint("SetJavaScriptEnabled")
/** Програма на телевізорі: Android TV, Google TV, Fire TV (керують пультом, а не дотиком) */
fun anyplayIsTv(context: Context): Boolean =
	(context.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager)?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
		context.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)

fun anyplayWebView(activity: Activity, transparent: Boolean): WebView
{
	val web = WebView(activity)
	if(anyplayIsTv(activity))
	{
		// телевізор: сторінка вмикає керування пультом (tv.js — стрілки, OK, підсвічена кнопка)
		web.settings.userAgentString = web.settings.userAgentString + " AnyPlayTV"
		// ✕ (A) на геймпаді — «вибрати», як OK на пульті
		web.setOnKeyListener { v, code, ev ->
			if(code == KeyEvent.KEYCODE_BUTTON_A && (ev.action == KeyEvent.ACTION_DOWN || ev.action == KeyEvent.ACTION_UP))
			{
				v.dispatchKeyEvent(KeyEvent(ev.downTime, ev.eventTime, ev.action, KeyEvent.KEYCODE_DPAD_CENTER, ev.repeatCount))
				true
			}
			else false
		}
	}
	web.setBackgroundColor(if(transparent) Color.TRANSPARENT else AnyPlayStyle.BG1)
	web.settings.javaScriptEnabled = true
	web.settings.domStorageEnabled = true
	// сторінці потрібні лише її файли з assets (вони доступні й так): жодних файлів телефона і content:// —
	// на старих Android без оновленого WebView доступ до файлів інакше увімкнений
	web.settings.allowFileAccess = false
	web.settings.allowContentAccess = false
	web.overScrollMode = View.OVER_SCROLL_NEVER
	web.isVerticalScrollBarEnabled = false
	web.isHorizontalScrollBarEnabled = false
	// 172: карта gta6map.io у рамці: її вхід (cookie) має зберігатись, і в неї додаємо скрипт керування
	CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)
	try
	{
		if(WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT))
			WebViewCompat.addDocumentStartJavaScript(web, MAP_LOADER, setOf("https://gta6map.io"))
	}
	catch(e: Exception) {}
	web.webViewClient = object: WebViewClient()
	{
		// сторінка лише наша, з програми: будь-яке інше посилання відкриваємо в браузері
		override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean
		{
			val url = request.url.toString()
			if(url.startsWith("file:///android_asset/anyplay/"))
				return false
			// 172: карта GTA VI (сайт gta6map.io у рамці меню гри) ходить у своїй рамці, сторінку меню не чіпає
			if(!request.isForMainFrame && url.startsWith("https://"))
				return false
			openExternal(activity, url)
			return true
		}
		// 195: реклама на карті GTA VI — порожня відповідь замість завантаження
		override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse?
		{
			if(isAdHost(request.url.host))
				return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
			return null
		}
	}
	return web
}

/** Обгортка для сторінки: відступи від системних панелей, вирізу екрана й клавіатури; під панелями видно тло */
fun anyplayFrame(activity: Activity, web: WebView, background: Drawable?): FrameLayout
{
	val frame = FrameLayout(activity)
	frame.background = background
	frame.addView(web, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
	ViewCompat.setOnApplyWindowInsetsListener(frame) { v, insets ->
		val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
		val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
		v.setPadding(bars.left, bars.top, bars.right, maxOf(bars.bottom, ime.bottom))
		WindowInsetsCompat.CONSUMED
	}
	return frame
}

/**
 * Міст сторінка ↔ програма (у сторінці це window.AnyPlay).
 * alive — чи сторінка ще на екрані; host — головний екран або гра (без нього сторінка лише бронює й показує довідку).
 */
class AnyPlayBridge(private val activity: Activity, private val web: WebView, private val alive: () -> Boolean,
	private val host: AnyPlayHost?, private val onClose: () -> Unit)
{
	private val haptics = ButtonHaptics(activity)

	/**
	 * 196: Android додає міст у КОЖНУ рамку сторінки, тож його бачить і чужий сайт карти (gta6map.io). Тому перший
	 * аргумент кожної команди — ключ, який знає лише наша сторінка (адреса pageUrl; рамка з іншого сайту прочитати її
	 * не може). Без ключа команда нічого не робить. Сторінка app.html додає ключ сама.
	 */
	private val key = ByteArray(16).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }

	fun pageUrl(page: String) = "$ANYPLAY_PAGE?k=$key#$page"

	private fun ok(k: String?) = k == key

	/** Команда в головному потоці, якщо ключ правильний */
	private fun ui(k: String?, block: () -> Unit)
	{
		if(ok(k))
			activity.runOnUiThread { block() }
	}

	/**
	 * Запити сторінки до сервера з токеном пристрою. Дозволені лише API програми, друзі й подарунки (етап 7)
	 * і «Передати повністю» — нічого іншого сторінка від імені пристрою не просить.
	 */
	@JavascriptInterface
	fun req(k: String?, id: Int, method: String, path: String, body: String)
	{
		if(!ok(k))
			return
		if(!ANYPLAY_REQ_PATHS.any { path.startsWith(it) } || path.contains(".."))
			return
		anyplayIo.execute {
			val json = if(body.isEmpty()) null else try { JSONObject(body) } catch(e: Exception) { null }
			val r = AnyPlayCloud.request(activity, if(method == "POST") "POST" else "GET", path, json)
			val text = JSONObject.quote(r.json.toString())
			activity.runOnUiThread {
				if(alive())
					web.evaluateJavascript("window.__anyplayResp($id, ${r.status}, $text)", null)
			}
		}
	}

	/** 149: «Надіслати журнал» вручну (меню гри, допомога): без обмеження частоти, з результатом на екрані */
	@JavascriptInterface
	fun sendLog(k: String?)
	{
		if(!ok(k))
			return
		AnyPlayCloud.uploadLog(activity, "complaint", "Клієнт сам надіслав журнал", force = true) { code ->
			activity.runOnUiThread {
				Toast.makeText(activity, if(code == 200) tr("Журнал надіслано, дякуємо") else tr("Журнал не надіслано (код {0}). Спробуй ще раз.", code), Toast.LENGTH_LONG).show()
			}
		}
	}

	@JavascriptInterface
	fun copy(k: String?, text: String)
	{
		if(!ok(k))
			return
		val cm = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
		cm.setPrimaryClip(ClipData.newPlainText("AnyPlay", text))
	}

	@JavascriptInterface
	fun open(k: String?, url: String)
	{
		if(!ok(k))
			return
		if(url.startsWith("https://"))
			activity.runOnUiThread { openExternal(activity, url) }
	}

	/**
	 * 182: вхід на карту gta6map.io спільний для всіх пристроїв клієнта. Сайт тримає вхід у cookie HttpOnly,
	 * сторінка їх не бачить, тож читає й ставить їх програма; сторінка (app.html) обмінюється ними з сервером.
	 * Лише cookie входу (назва з auth/session) і лише для gta6map.io.
	 */
	@JavascriptInterface
	fun mapCookies(k: String?, id: Int): String
	{
		if(!ok(k))
			return ""
		val arr = JSONArray()
		val raw = try { CookieManager.getInstance().getCookie(MAP_ORIGIN) } catch(e: Exception) { null } ?: ""
		for(part in raw.split(";"))
		{
			val p = part.trim()
			val i = p.indexOf('=')
			if(i <= 0)
				continue
			val name = p.substring(0, i)
			if(MAP_AUTH.containsMatchIn(name))
				arr.put(JSONObject().put("name", name).put("value", p.substring(i + 1)))
		}
		return arr.toString()
	}

	@JavascriptInterface
	fun setMapCookies(k: String?, id: Int, json: String): String
	{
		if(!ok(k))
			return ""
		val cm = CookieManager.getInstance()
		val now = System.currentTimeMillis() / 1000
		val arr = try { JSONArray(json) } catch(e: Exception) { JSONArray() }
		for(i in 0 until minOf(arr.length(), 8))
		{
			val c = arr.optJSONObject(i) ?: continue
			val name = c.optString("name")
			val value = c.optString("value")
			if(!MAP_AUTH.containsMatchIn(name) || !Regex("[A-Za-z0-9_.\\-]+").matches(name) || value.isEmpty() || value.contains(';'))
				continue
			val exp = c.optLong("expires", 0)
			val age = if(exp > now) exp - now else 7 * 86400L
			// карта в рамці сторінки програми: SameSite=None, щоб вхід доходив до сайту і там
			cm.setCookie(MAP_ORIGIN, "$name=$value; Path=/; Max-Age=$age; Secure; HttpOnly; SameSite=None")
		}
		cm.flush()
		return "ok"
	}

	@JavascriptInterface
	fun close(k: String?) = ui(k) { if(alive()) onClose() }

	/** Поділитися текстом (запрошення в друзі): системне вікно «Надіслати» — Telegram, Viber тощо */
	@JavascriptInterface
	fun share(k: String?, text: String) = ui(k) {
		if(!alive())
			return@ui
		try
		{
			activity.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), tr("Надіслати запрошення")))
		}
		catch(e: ActivityNotFoundException)
		{
			copy(k, text)
			Toast.makeText(activity, tr("Посилання скопійовано"), Toast.LENGTH_LONG).show()
		}
	}

	/** «Дивитись»: трансляція друга (код кімнати) на сторінці сервера watch.html — відео, голос, чат, керування помічника */
	@JavascriptInterface
	fun watch(k: String?, code: String) = ui(k) {
		if(alive() && Regex("[A-Za-z0-9]{1,12}").matches(code))
			// без геймпада помічнику потрібні екранні кнопки (на планшеті сторінка сама їх не показує)
			AnyPlayPageActivity.open(activity, "/app/watch.html?r=" + code.uppercase() + if(hasGamepad()) "" else "&pad=1",
				AnyPlayPageActivity.KIND_WATCH)
	}

	/** Сторінка сервера в програмі: друзі й подарунки (book.html, лише вона) */
	@JavascriptInterface
	fun page(k: String?, path: String) = ui(k) {
		if(alive() && path.startsWith("/app/book.html") && !path.contains(".."))
			AnyPlayPageActivity.open(activity, path)
	}

	@JavascriptInterface
	fun haptic(k: String?) = ui(k) { haptics.trigger() }

	@JavascriptInterface
	fun psnLogin(k: String?, create: Boolean) = ui(k) {
		PsnLoginDialog(activity, create) { error ->
			if(error != null)
				Toast.makeText(activity, error, Toast.LENGTH_LONG).show()
			else
				Toast.makeText(activity, tr("Вхід у PSN виконано. Адміністратор додасть твій профіль на приставку — це займе кілька хвилин."), Toast.LENGTH_LONG).show()
			if(alive())
				web.evaluateJavascript("window.__anyplayEvent && window.__anyplayEvent('psn')", null)
		}.show()
	}

	/** Стан для сторінки від головного екрана чи гри */
	@JavascriptInterface
	fun info(k: String?): String = if(!ok(k)) "" else host?.info() ?: "{}"

	@JavascriptInterface
	fun action(k: String?, name: String, arg: String) = ui(k) { if(alive()) host?.action(name, arg) }

	/** 124: трансляція з телефона — стан для меню гри (AnyPlayLive.info) */
	@JavascriptInterface
	fun live(k: String?): String = if(!ok(k)) "" else AnyPlayLive.info().toString()

	/** 124: керування трансляцією з меню гри: start (arg «1» — зі звуком гри), stop, audio, chat */
	@JavascriptInterface
	fun liveDo(k: String?, name: String, arg: String) = ui(k) {
		if(!alive())
			return@ui
		when(name)
		{
			"start" -> AnyPlayLive.start(activity, arg != "0")
			"stop" -> AnyPlayLive.stop()
			"audio" -> AnyPlayLive.setGameAudio(arg == "1")
			"chat" -> AnyPlayLive.sendChat(arg)
		}
	}

	/** Якість картинки: {auto, level, name, levels} */
	@JavascriptInterface
	fun quality(k: String?): String = if(!ok(k)) "" else AnyPlayQuality.json(activity).toString()

	/** Кольори картинки: {brightness, contrast, saturation, warmth}, кожне -50..50 */
	@JavascriptInterface
	fun picture(k: String?): String = if(!ok(k)) "" else AnyPlayPicture.json(activity).toString()

	/** Змінити кольори (JSON з тими самими ключами; порожній об'єкт — без змін). Повертає нові значення. */
	@JavascriptInterface
	fun setPicture(k: String?, json: String): String
	{
		if(!ok(k))
			return ""
		val o = try { JSONObject(json) } catch(e: Exception) { JSONObject() }
		AnyPlayPicture.set(activity, o)
		activity.runOnUiThread { if(alive()) host?.pictureChanged() }
		return picture(k)
	}

	/** Кольори до типових (усе на нулі) */
	@JavascriptInterface
	fun resetPicture(k: String?): String
	{
		if(!ok(k))
			return ""
		AnyPlayPicture.reset(activity)
		activity.runOnUiThread { if(alive()) host?.pictureChanged() }
		return picture(k)
	}

	/** 125: вібрація {rumble 0..3, buttons 0..2, analog, amp} */
	@JavascriptInterface
	fun feel(k: String?): String = if(!ok(k)) "" else AnyPlayHaptics.json(activity).toString()

	@JavascriptInterface
	fun setFeel(k: String?, json: String): String
	{
		if(!ok(k))
			return ""
		val o = try { JSONObject(json) } catch(e: Exception) { JSONObject() }
		AnyPlayHaptics.set(activity, o)
		return feel(k)
	}

	/** «Спробувати»: rumble | buttons | trigger */
	@JavascriptInterface
	fun feelTest(k: String?, what: String) = ui(k) { if(alive()) AnyPlayHaptics.demo(activity, what) }

	/** 125: статистика під час гри: 0 вимкнено, 1 коротко, 2 докладно */
	@JavascriptInterface
	fun hud(k: String?): Int = if(!ok(k)) 0 else AnyPlayStatsHud.mode(activity)

	@JavascriptInterface
	fun setHud(k: String?, mode: Int): Int
	{
		if(!ok(k))
			return 0
		AnyPlayStatsHud.setMode(activity, mode)
		return hud(k)
	}

	/** 13.12: сторінка відкрила (true) чи закрила оплату, баланс, бронювання чи PSN — адміну тоді не знімаємо меню */
	@JavascriptInterface
	fun privateScreen(k: String?, on: Boolean)
	{
		if(!ok(k))
			return
		AnyPlayScreenShot.privateScreen = on
	}

	/** choice: -1 — «Авто», 0..3 — сталий рівень. Повертає нову якість. */
	@JavascriptInterface
	fun setQuality(k: String?, choice: Int): String
	{
		if(!ok(k))
			return ""
		if(AnyPlayQuality.select(activity, choice))
			activity.runOnUiThread { if(alive()) host?.qualityChanged() }
		return quality(k)
	}
}

/**
 * Повноекранне вікно зі сторінкою AnyPlay. page: book | mine | extend | psn | help | quality | menu | menu:extend.
 * overGame — меню під час гри: напівпрозоре (видно гру), системні панелі сховані.
 */
class AnyPlayWebDialog(private val activity: Activity, private val page: String, private val host: AnyPlayHost? = null,
	private val overGame: Boolean = false, private val onClosed: () -> Unit = {}):
	Dialog(activity, R.style.AnyPlayTheme)
{
	private lateinit var web: WebView

	override fun onCreate(savedInstanceState: Bundle?)
	{
		super.onCreate(savedInstanceState)
		web = anyplayWebView(activity, overGame)
		val bridge = AnyPlayBridge(activity, web, { isShowing }, host) { dismiss() }
		web.addJavascriptInterface(bridge, "AnyPlay")
		setContentView(anyplayFrame(activity, web, if(overGame) null else AnyPlayStyle.background()),
			ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
		window?.let { w ->
			w.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
			WindowCompat.setDecorFitsSystemWindows(w, false)
			// без цього Android 7–10 не повідомляє висоту клавіатури, і вона закриває поле вводу (оплата)
			@Suppress("DEPRECATION")
			w.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
			if(overGame)
			{
				w.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
				w.setFormat(PixelFormat.TRANSLUCENT)
				w.clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
				if(Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
					w.attributes = w.attributes.also { it.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES }
				WindowCompat.getInsetsController(w, w.decorView).let {
					it.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
					it.hide(WindowInsetsCompat.Type.systemBars())
				}
			}
			else
			{
				w.statusBarColor = Color.TRANSPARENT
				w.navigationBarColor = Color.TRANSPARENT
			}
		}
		web.loadUrl(bridge.pageUrl(page))
		if(overGame)
			AnyPlayScreenShot.setMenu(this)   // 13.12: меню поверх гри теж видно в «Екрані програми» для адміна
		setOnDismissListener {
			if(overGame)
				AnyPlayScreenShot.setMenu(null)
			web.removeJavascriptInterface("AnyPlay")
			web.destroy()
			onClosed()
		}
	}

	override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean
	{
		if(keyCode == KeyEvent.KEYCODE_BACK)
		{
			web.evaluateJavascript("window.__anyplayBack ? window.__anyplayBack() : false") {
				if(it != "true")
					dismiss()
			}
			return true
		}
		return super.onKeyDown(keyCode, event)
	}
}

/** Вхід у PSN на сторінці Sony. onDone(null) — вдалося; onDone(текст) — помилка; закрили самі — onDone не кличемо з помилкою */
class PsnLoginDialog(private val activity: Activity, private val create: Boolean, private val admin: Boolean = false, private val onDone: (String?) -> Unit):
	Dialog(activity, R.style.AnyPlayTheme)
{
	private lateinit var web: WebView
	private lateinit var progress: View
	private var progressText: TextView? = null
	private var finished = false

	@SuppressLint("SetJavaScriptEnabled")
	override fun onCreate(savedInstanceState: Bundle?)
	{
		super.onCreate(savedInstanceState)
		val root = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(AnyPlayStyle.BG1) }
		val density = activity.resources.displayMetrics.density
		val bar = LinearLayout(activity).apply {
			orientation = LinearLayout.HORIZONTAL
			gravity = Gravity.CENTER_VERTICAL
			setPadding((14 * density).toInt(), (10 * density).toInt(), (14 * density).toInt(), (10 * density).toInt())
		}
		bar.addView(TextView(activity).apply {
			text = "✕"
			textSize = 20f
			setTextColor(AnyPlayStyle.INK)
			setPadding((8 * density).toInt(), (4 * density).toInt(), (16 * density).toInt(), (4 * density).toInt())
			setOnClickListener { dismiss() }
		})
		bar.addView(TextView(activity).apply {
			text = if(admin) tr("Спільний акаунт: вхід у PSN") else if(create) tr("Реєстрація й вхід у PSN") else tr("Вхід у PSN: пароль бачить лише Sony")
			textSize = 15f
			typeface = AnyPlayStyle.display(activity)
			isAllCaps = true
			letterSpacing = 0.08f
			setTextColor(AnyPlayStyle.INK)
		})
		root.addView(bar)
		val frame = FrameLayout(activity)
		web = WebView(activity)
		web.settings.javaScriptEnabled = true
		web.settings.domStorageEnabled = true
		web.settings.allowFileAccess = false   // сторінка Sony: файли телефона їй ні до чого
		web.settings.allowContentAccess = false
		// звичайний мобільний браузер: Sony інколи не пускає «вбудовані» вікна
		web.settings.userAgentString = web.settings.userAgentString.replace("; wv", "")
		// попередній вхід не підставляємо: клієнт має сам обрати акаунт
		CookieManager.getInstance().removeAllCookies(null)
		CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)
		web.webViewClient = object: WebViewClient()
		{
			override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean = handle(request.url)
			override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?)
			{
				handle(Uri.parse(url))
			}
			// 149: поки сторінка Sony вантажиться — не білий екран, а «Відкриваємо…»; показалась — ховаємо
			override fun onPageCommitVisible(view: WebView, url: String)
			{
				if(!finished && progressText?.text?.startsWith(tr("Відкриваємо")) == true)
					progress.visibility = View.GONE
			}
		}
		web.setBackgroundColor(AnyPlayStyle.BG1)
		frame.addView(web, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
		progress = LinearLayout(activity).apply {
			orientation = LinearLayout.VERTICAL
			gravity = Gravity.CENTER
			background = AnyPlayStyle.background()
			visibility = View.VISIBLE
			addView(ProgressBar(activity))
			addView(TextView(activity).apply {
				progressText = this
				text = tr("Відкриваємо сторінку входу Sony…")
				textSize = 16f
				typeface = AnyPlayStyle.body(activity)
				setTextColor(AnyPlayStyle.INK)
				// 153: у вертикальному LinearLayout текст займає всю ширину — без цього він стояв ліворуч, а не під колом
				gravity = Gravity.CENTER
				setPadding((24 * density).toInt(), (16 * density).toInt(), (24 * density).toInt(), 0)
			})
		}
		frame.addView(progress, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
		root.addView(frame, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
		setContentView(root)
		window?.let { w ->
			w.setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
			// відступи від системних панелей рахуємо самі (на Android 15 вікно все одно на весь екран)
			WindowCompat.setDecorFitsSystemWindows(w, false)
			// без цього Android 7–10 не повідомляє висоту клавіатури, і вона закриває поля входу Sony
			@Suppress("DEPRECATION")
			w.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
			w.statusBarColor = Color.TRANSPARENT
			w.navigationBarColor = Color.TRANSPARENT
		}
		ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
			val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout())
			val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
			v.setPadding(bars.left, bars.top, bars.right, maxOf(bars.bottom, ime.bottom))
			WindowInsetsCompat.CONSUMED
		}
		web.loadUrl(AnyPlayPsn.pageUrl(create))
		setOnDismissListener { web.destroy() }
	}

	/** Sony після входу веде на сторінку «redirect» з кодом — забираємо його й далі все робимо самі */
	private fun handle(uri: Uri): Boolean
	{
		if(!uri.toString().startsWith(AnyPlayPsn.REDIRECT_PAGE))
			return false
		if(finished)
			return true
		val code = uri.getQueryParameter("code")
		if(code.isNullOrEmpty())
		{
			finished = true
			dismiss()
			onDone(tr("Sony не завершила вхід. Спробуй ще раз."))
			return true
		}
		finished = true
		progressText?.text = tr("Перевіряємо вхід у Sony…")
		progress.visibility = View.VISIBLE
		web.stopLoading()
		anyplayIo.execute {
			val error = if(admin) AnyPlayPsn.finishAdmin(activity, code) else AnyPlayPsn.finishLogin(activity, code)
			activity.runOnUiThread {
				if(isShowing)
					dismiss()
				onDone(error)
			}
		}
		return true
	}

	override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean
	{
		if(keyCode == KeyEvent.KEYCODE_BACK && !finished && web.canGoBack())
		{
			web.goBack()
			return true
		}
		return super.onKeyDown(keyCode, event)
	}
}
