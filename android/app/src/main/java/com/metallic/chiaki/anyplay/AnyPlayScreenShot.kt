// AnyPlay 13.12: «Екран програми» для власника в CRM. Коли адмін дивиться гру клієнта в режимі «Екран програми»,
// програма раз на секунду знімає весь екран так, як його бачить клієнт: гру (SurfaceView), кнопки поверх неї і меню
// AnyPlay (вікно зі сторінкою, якщо відкрите), стискає в JPEG і шле на /api/app/preview?kind=screen.
// Поки на сторінці меню відкрито оплату, баланс, бронювання чи вхід у PSN (сторінка каже про це через
// AnyPlay.privateScreen), меню не знімаємо: адмін бачить лише гру (kind=private). Вікно входу в PSN від Sony
// окреме, і його ми не знімаємо ніколи. Клієнтові під час гри нічого не показуємо (так вирішив власник);
// про перегляд сказано в правилах і в політиці конфіденційності.
package com.metallic.chiaki.anyplay

import android.app.Activity
import android.app.Dialog
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.view.PixelCopy
import android.view.SurfaceView
import android.view.View
import android.view.Window
import androidx.annotation.RequiresApi
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.lang.ref.WeakReference
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.min
import kotlin.math.roundToInt

object AnyPlayScreenShot
{
	/** На сторінці меню зараз оплата, баланс, бронювання чи PSN */
	@Volatile var privateScreen = false
	private var menu: WeakReference<Dialog>? = null
	private val thread by lazy { HandlerThread("anyplay-shot").also { it.start() } }
	private val handler by lazy { Handler(thread.looper) }

	/** Меню AnyPlay поверх гри відкрилось (null — закрилось) */
	fun setMenu(d: Dialog?)
	{
		menu = d?.let { WeakReference(it) }
		privateScreen = false   // нове меню починає з головної сторінки; сторінка сама скаже, коли відкриє оплату
	}

	fun supported(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O

	/** Копія вікна чи поверхні. Блокує потік (не головний!) до 2 с. */
	@RequiresApi(Build.VERSION_CODES.O)
	private fun copy(w: Int, h: Int, request: (Bitmap, PixelCopy.OnPixelCopyFinishedListener) -> Unit): Bitmap?
	{
		if(w <= 0 || h <= 0 || Build.VERSION.SDK_INT < Build.VERSION_CODES.O)
			return null
		val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
		val done = CountDownLatch(1)
		var ok = false
		try
		{
			request(bmp, PixelCopy.OnPixelCopyFinishedListener { r -> ok = r == PixelCopy.SUCCESS; done.countDown() })
		}
		catch(e: Exception)
		{
			return null
		}
		if(!done.await(2, TimeUnit.SECONDS) || !ok)
		{
			bmp.recycle()
			return null
		}
		return bmp
	}

	private class Spot(val left: Int, val top: Int, val w: Int, val h: Int)

	private fun spot(v: View, origin: IntArray): Spot
	{
		val at = IntArray(2)
		v.getLocationOnScreen(at)
		return Spot(at[0] - origin[0], at[1] - origin[1], v.width, v.height)
	}

	/**
	 * Знімок екрана гри: JPEG і що в ньому (screen | private) або null. Викликати НЕ з головного потоку:
	 * розміри й положення вікон беремо на головному потоці, копії робить система.
	 */
	@RequiresApi(Build.VERSION_CODES.O)
	fun capture(activity: Activity, surface: SurfaceView, maxWidth: Int, quality: Int): Pair<ByteArray, String>?
	{
		if(!supported() || activity.isFinishing)
			return null
		// розміри й положення — на головному потоці
		var root: View? = null
		var rootSpot: Spot? = null
		var videoSpot: Spot? = null
		var menuWin: Window? = null
		var menuSpot: Spot? = null
		val priv = privateScreen
		val measured = CountDownLatch(1)
		activity.runOnUiThread {
			try
			{
				val decor = activity.window.decorView
				val origin = IntArray(2).also { decor.getLocationOnScreen(it) }
				root = decor
				rootSpot = Spot(0, 0, decor.width, decor.height)
				if(surface.isShown && surface.holder.surface.isValid)
					videoSpot = spot(surface, origin)
				val d = menu?.get()
				if(!priv && d != null && d.isShowing)
					d.window?.let { w -> menuWin = w; menuSpot = spot(w.decorView, origin) }
			}
			finally
			{
				measured.countDown()
			}
		}
		if(!measured.await(2, TimeUnit.SECONDS))
			return null
		val rs = rootSpot ?: return null
		if(root == null || rs.w <= 0 || rs.h <= 0)
			return null
		val scale = min(1f, maxWidth.toFloat() / rs.w)
		val outW = (rs.w * scale).roundToInt() and 1.inv()
		val outH = (rs.h * scale).roundToInt() and 1.inv()
		if(outW < 64 || outH < 36)
			return null
		val out = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
		val canvas = Canvas(out)
		canvas.drawColor(android.graphics.Color.BLACK)
		val paint = Paint(Paint.FILTER_BITMAP_FLAG)
		fun draw(b: Bitmap?, s: Spot)
		{
			if(b == null)
				return
			val dst = Rect((s.left * scale).roundToInt(), (s.top * scale).roundToInt(),
				((s.left + s.w) * scale).roundToInt(), ((s.top + s.h) * scale).roundToInt())
			canvas.drawBitmap(b, null, dst, paint)
			b.recycle()
		}
		// гра знизу (декодер пише прямо в SurfaceView, у копії вікна на її місці прозоро)
		videoSpot?.let { s ->
			// копія відео у меншому розмірі: менше пам'яті й швидше
			val w = (s.w * scale).roundToInt().coerceAtLeast(2)
			val h = (s.h * scale).roundToInt().coerceAtLeast(2)
			draw(copy(w, h) { b, l -> PixelCopy.request(surface, b, l, handler) }, s)
		}
		// кнопки й підказки поверх гри (вікно гри)
		draw(copy(rs.w, rs.h) { b, l -> PixelCopy.request(activity.window, b, l, handler) }, rs)
		// меню AnyPlay (окреме вікно зі сторінкою), якщо відкрите і там не оплата
		val mw = menuWin
		val ms = menuSpot
		if(mw != null && ms != null && ms.w > 0 && ms.h > 0)
			draw(copy(ms.w, ms.h) { b, l -> PixelCopy.request(mw, b, l, handler) }, ms)
		val bytes = ByteArrayOutputStream().use {
			out.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(25, 90), it)
			it.toByteArray()
		}
		out.recycle()
		return bytes to (if(priv) "private" else "screen")
	}

	/** Надіслати знімок. Повертає відповідь сервера (status 0 — немає зв'язку). Блокує потік. */
	fun upload(activity: Activity, jpeg: ByteArray, kind: String): Pair<Int, JSONObject>
	{
		var conn: HttpURLConnection? = null
		try
		{
			conn = URL(AnyPlayCloud.SERVER + "/api/app/preview?kind=" + kind).openConnection() as HttpURLConnection
			conn.requestMethod = "POST"
			conn.connectTimeout = 15000
			conn.readTimeout = 15000
			conn.doOutput = true
			conn.setRequestProperty("Content-Type", "image/jpeg")
			conn.setRequestProperty("X-AnyPlay-Build", AnyPlayCloud.BUILD.toString())
			conn.setRequestProperty("X-AnyPlay-Platform", "android")
			val token = AnyPlayCloud.token(activity)
			if(token.isNotEmpty())
				conn.setRequestProperty("Authorization", "Bearer $token")
			conn.outputStream.use { it.write(jpeg) }
			val status = conn.responseCode
			val stream = if(status in 200..299) conn.inputStream else conn.errorStream
			val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
			return status to (try { JSONObject(text) } catch(e: Exception) { JSONObject() })
		}
		catch(e: Exception)
		{
			return 0 to JSONObject()
		}
		finally
		{
			conn?.disconnect()
		}
	}
}
