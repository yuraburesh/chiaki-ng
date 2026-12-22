// AnyPlay 165: гра в браузері чи Telegram — «хост» на проміжному сервері у Варшаві.
//
// Сам нічого не показує й не розкодовує. Підключається до PS5 через WireGuard (як програма клієнта, ключами прив'язки,
// які дає сервер бота), і ті самі стиснені кадри H.264 та пакети Opus пересилає в Cloudflare SFU як «трансляцію»
// клієнта (той самий шлях, що «Трансляція для друзів» у програмі на комп'ютері). Браузер клієнта відкриває сторінку
// трансляції (watch.html) у режимі гри: сервер одразу дає йому керування, а ввід (клавіатура, геймпад, кнопки на
// екрані) приходить сюди каналом «input» і йде в приставку.
//
// Завдання бере в сервера бота: POST /api/webplay/host/poll з ключем хоста. Сервер дає тимчасовий токен пристрою
// клієнта (як у програми), з ним хост питає /api/app/session (ключі PS5) і /api/live/* (кімната й SFU).
//
// 192: відео йде в браузер клієнта ще й напряму (Варшава → браузер), без Cloudflare: див. «пряме з'єднання» нижче.
// Кімната в Cloudflare лишається для глядачів і як запасний шлях, коли напряму не виходить.
//
// Запуск: anyplay-webhost --server https://… --key <ключ хоста> [--ps5 192.168.1.50]
// (ключ і адресу можна дати й змінними ANYPLAY_HOST_KEY, ANYPLAY_SERVER, ANYPLAY_PS5).

#include "anyplaylivemedia.h"

#include <chiaki/session.h>
#include <chiaki/discovery.h>
#include <chiaki/log.h>
#include <chiaki/controller.h>
#include <chiaki/common.h>

#include <QCoreApplication>
#include <QCommandLineParser>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QUdpSocket>
#include <QHostAddress>
#include <QNetworkDatagram>
#include <QPointer>
#include <QTimer>
#include <QDateTime>
#include <QtEndian>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <functional>
#include <memory>
#include <mutex>
#include <vector>

static const int kBuild = 192;
static const char *const kTrackVideo = "video";
static const char *const kTrackGame = "game";
static const int kInputPacketSize = 28;
static const uint8_t kInputMagic = 0xA7;
static const uint8_t kInputVersion = 1;
static const int kInputStaleMs = 500;
static const int kKeyMinGapMs = 700;
// 192: пряме з'єднання: канали даних з наперед відомими номерами (однакові у watch.html) і порти UDP на сервері
static const int kDirectInput = 1;
static const int kDirectEvents = 2;
// У Google Cloud для цих портів потрібне правило брандмауера (UDP, вхідні): без нього напряму з'єднуються домашні мережі, а
// мобільний інтернет часто лишається на шляху через SFU
static const uint16_t kDirectPortBegin = 50000;
static const uint16_t kDirectPortEnd = 50019;
static const int kDirectSilentMs = 3000;   // сторінка не підтверджує пряму картинку довше: знову шлемо відео в SFU

static qint64 nowMs() { return QDateTime::currentMSecsSinceEpoch(); }

// 166: журнал ще й на сервер (діагностика без SSH): останні рядки кожні 5 с
static std::mutex g_log_mutex;
static QStringList g_log;

static void say(const QString &s)
{
	const QString line = QDateTime::currentDateTime().toString("HH:mm:ss") + QLatin1Char(' ') + s;
	fprintf(stderr, "%s\n", line.toUtf8().constData());
	fflush(stderr);
	if(s.contains(QLatin1String("offset 0")) || s.startsWith(QLatin1String("[chiaki]      ")))
		return;   // шістнадцяткові дампи chiaki на сервер не шлемо
	std::lock_guard<std::mutex> lock(g_log_mutex);
	g_log.append(line.left(300));
	while(g_log.size() > 400)
		g_log.removeFirst();
}

static QString compact(const QJsonObject &o) { return QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact)); }

class Host : public QObject
{
public:
	Host(const QString &server, const QString &key, const QString &ps5) : server_(server), key_(key), ps5_(ps5)
	{
		anyplaylive::setLogger([](const std::string &l) { say(QStringLiteral("[media] ") + QString::fromStdString(l)); });
		chiaki_log_init(&log_, CHIAKI_LOG_ALL & ~(CHIAKI_LOG_VERBOSE | CHIAKI_LOG_DEBUG), [](ChiakiLogLevel, const char *msg, void *) {
			say(QStringLiteral("[chiaki] ") + QString::fromUtf8(msg));
		}, nullptr);
		poll_timer_.setInterval(3000);
		connect(&poll_timer_, &QTimer::timeout, this, &Host::pollJob);
		tick_timer_.setInterval(2000);
		connect(&tick_timer_, &QTimer::timeout, this, &Host::tick);
		input_timer_.setInterval(250);
		connect(&input_timer_, &QTimer::timeout, this, &Host::inputWatch);
		log_timer_.setInterval(5000);
		connect(&log_timer_, &QTimer::timeout, this, &Host::flushLog);
		log_timer_.start();
		hello_timer_.setInterval(1000);
		connect(&hello_timer_, &QTimer::timeout, this, &Host::sendHello);
		// 189: що запущено на приставці (для фішок GTA VI в програмах): раз на 10 с питаємо її «пошуком», як програми вдома
		game_timer_.setInterval(10000);
		connect(&game_timer_, &QTimer::timeout, this, &Host::askGame);
		connect(&game_sock_, &QUdpSocket::readyRead, this, &Host::gameReply);
	}

	void start()
	{
		say(QStringLiteral("AnyPlay webhost %1: сервер %2, PS5 %3").arg(kBuild).arg(server_, ps5_.isEmpty() ? QStringLiteral("(з сервера)") : ps5_));
		poll_timer_.start();
		pollJob();
		if(!ps5_.isEmpty() && game_sock_.bind(QHostAddress::AnyIPv4, 0))
		{
			game_timer_.start();
			askGame();
		}
	}

private:
	// ───────── що запущено на приставці (189) ─────────
	// Пакет SRCH на UDP 9302; приставка відповідає «HTTP/1.1 200 Ok» (увімкнена) або «620 Server Standby» і полями
	// running-app-titleid / running-app-name, якщо відкрита гра. Сервер бере це в poll і state (поле game).
	void askGame()
	{
		static const QByteArray srch("SRCH * HTTP/1.1\ndevice-discovery-protocol-version:00030010\n");
		game_sock_.writeDatagram(srch, QHostAddress(ps5_), 9302);
	}
	void gameReply()
	{
		while(game_sock_.hasPendingDatagrams())
		{
			const QByteArray raw = game_sock_.receiveDatagram().data();
			const QStringList lines = QString::fromUtf8(raw).remove(QLatin1Char('\r')).split(QLatin1Char('\n'));
			if(lines.isEmpty() || !lines.first().startsWith(QLatin1String("HTTP/1.1 ")))
				continue;
			QJsonObject g{{"status", lines.first().mid(9).trimmed()}};
			for(const QString &ln : lines)
			{
				const int c = ln.indexOf(QLatin1Char(':'));
				if(c <= 0)
					continue;
				const QString k = ln.left(c).trimmed().toLower(), v = ln.mid(c + 1).trimmed();
				if(k == QLatin1String("running-app-titleid"))
					g["titleId"] = v;
				else if(k == QLatin1String("running-app-name"))
					g["title"] = v;
			}
			const QString was = game_.value("titleId").toString() + QLatin1Char('|') + game_.value("status").toString();
			if(was != g.value("titleId").toString() + QLatin1Char('|') + g.value("status").toString() || !game_at_)
				say(QStringLiteral("приставка: %1, гра: %2 %3").arg(g.value("status").toString(), g.value("titleId").toString(), g.value("title").toString()));
			game_ = g;
			game_at_ = nowMs();
		}
	}
	// свіжа відповідь (до 30 с) — у тіло poll і state
	void addGame(QJsonObject &b) const
	{
		if(game_at_ && nowMs() - game_at_ < 30000)
			b["game"] = game_;
	}

	// ───────── HTTP ─────────
	using Done = std::function<void(int status, const QJsonObject &o)>;
	void http(const QString &path, const QJsonObject &body, Done done, bool get = false, bool bearer = true)
	{
		QNetworkRequest req(QUrl(server_ + path));
		req.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
		req.setTransferTimeout(20000);
		req.setRawHeader("X-AnyPlay-Build", QByteArray::number(kBuild));
		req.setRawHeader("X-AnyPlay-Platform", "webhost");
		if(bearer && !device_token_.isEmpty())
			req.setRawHeader("Authorization", "Bearer " + device_token_.toUtf8());
		QNetworkReply *r = get ? nam_.get(req) : nam_.post(req, QJsonDocument(body).toJson(QJsonDocument::Compact));
		connect(r, &QNetworkReply::finished, this, [r, done]() {
			r->deleteLater();
			const int st = r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
			const QJsonObject o = QJsonDocument::fromJson(r->readAll()).object();
			if(done)
				done(st, o);
		});
	}
	void flushLog()
	{
		QStringList lines;
		{
			std::lock_guard<std::mutex> lock(g_log_mutex);
			lines.swap(g_log);
		}
		if(lines.isEmpty())
			return;
		http(QStringLiteral("/api/webplay/host/log"), QJsonObject{{"key", key_}, {"lines", QJsonArray::fromStringList(lines)}}, nullptr, false, false);
	}
	// повідомлення клієнтові каналом даних: через SFU і напряму (він слухає той канал, яким зараз грає)
	void tell(bool input, const QJsonObject &o)
	{
		const std::string text = compact(o).toStdString();
		const int id = input ? input_channel_.load() : events_channel_;
		if(peer_ && id >= 0)
			peer_->send(id, text);
		if(const auto d = direct())
			d->peer->send(input ? kDirectInput : kDirectEvents, text);
	}
	void live(const char *path, QJsonObject body, Done done)
	{
		if(!member_token_.isEmpty() && !body.contains("token"))
			body["token"] = member_token_;
		http(QString::fromLatin1(path), body, [path, done](int st, const QJsonObject &o) {
			if(st != 200 && strcmp(path, "/api/live/poll") != 0)
				say(QStringLiteral("%1: %2 %3").arg(QString::fromLatin1(path)).arg(st).arg(compact(o).left(300)));
			done(st, o);
		});
	}
	void report(const QString &state, const QString &text = QString())
	{
		if(job_id_ <= 0)
			return;
		QJsonObject b{{"key", key_}, {"jobId", job_id_}, {"state", state}, {"text", text}, {"code", room_code_}};
		addGame(b);
		const qint64 job = job_id_;
		http(QStringLiteral("/api/webplay/host/state"), b, [this, job](int, const QJsonObject &o) {
			if(job == job_id_ && o.value("stop").toBool() && !stopping_)
				finish(QStringLiteral("сервер каже зупинитись: ") + o.value("why").toString(), false);
			// 185: клієнт змінив якість у меню: перепідключаємо лише приставку, кімната й з'єднання з глядачами лишаються
			else if(job == job_id_ && o.contains("res") && !stopping_)
				switchRes(o.value("res").toString() == QStringLiteral("1080p"), o.value("kbps").toInt(kbps_));
		}, false, false);
	}

	void switchRes(bool hd, int kbps)
	{
		if(hd == hd_ || switching_ || !is_live_ || stopping_ || !session_)
			return;
		say(QStringLiteral("міняю якість: %1 → %2").arg(hd_ ? "1080p" : "720p", hd ? "1080p" : "720p"));
		switching_ = true;
		switch_at_ = nowMs();
		hd_ = hd;
		kbps_ = kbps;
		fwd_.setPaceKbps(qBound(3000, qMax(kbps_, 12000) * 2, 30000));
		fwd_.waitKey("res");   // заголовок нової роздільності прийде в потоці, далі з першого ключового
		releaseInput();
		{
			std::lock_guard<std::mutex> lock(input_mutex_);
			session_running_ = false;
		}
		chiaki_session_stop(session_.get());
		chiaki_session_join(session_.get());
		chiaki_session_fini(session_.get());
		session_.reset();
		session_gen_.fetch_add(1);   // події старої сесії (QUIT уже в черзі) більше не рахуються
		attempt_ = 0;
		QTimer::singleShot(1000, this, [this]() { if(!stopping_ && switching_) connectPs5(con_); });
	}

	// ───────── завдання ─────────
	void pollJob()
	{
		if(job_id_ > 0 || polling_)
			return;
		polling_ = true;
		QJsonObject pb{{"key", key_}, {"build", kBuild}};
		addGame(pb);
		http(QStringLiteral("/api/webplay/host/poll"), pb, [this](int st, const QJsonObject &o) {
			polling_ = false;
			if(st == 401 || st == 403)
			{
				say(QStringLiteral("сервер не прийняв ключ хоста (%1)").arg(st));
				return;
			}
			const QJsonObject job = o.value("job").toObject();
			if(job.isEmpty() || job_id_ > 0)
				return;
			job_id_ = job.value("id").toVariant().toLongLong();
			device_token_ = job.value("token").toString();
			kbps_ = job.value("kbps").toInt(6000);
			hd_ = job.value("res").toString() == QStringLiteral("1080p");   // 184: клієнт обрав 1080p у меню «Зображення»
			say(QStringLiteral("завдання %1: клієнт %2").arg(job_id_).arg(job.value("name").toString()));
			report(QStringLiteral("starting"));
			fetchConsole();
		}, false, false);
	}

	void fetchConsole()
	{
		QJsonObject b{{"platform", "webhost"}, {"build", kBuild}, {"device", "AnyPlay у браузері"}};
		http(QStringLiteral("/api/app/session"), b, [this](int st, const QJsonObject &o) {
			if(stopping_)
				return;
			const QJsonObject con = o.value("console").toObject();
			if(st != 200 || o.value("state").toString() != QLatin1String("play") || con.isEmpty())
			{
				finish(QStringLiteral("гра зараз недоступна (%1, %2)").arg(st).arg(o.value("state").toString()), true,
				       o.value("state").toString() == QLatin1String("other_device")
				           ? QStringLiteral("Гра вже йде на іншому пристрої. Закрий її там і спробуй ще раз.")
				           : QStringLiteral("Зараз немає твоєї броні, тож приставка не відкриється."));
				return;
			}
			con_ = con;
			attempt_ = 0;
			wakePs5(con);
			// приставка може спати: даємо їй прокинутись, далі connectPs5 сам повторить спробу (до 4 разів)
			QTimer::singleShot(1500, this, [this]() { if(!stopping_) connectPs5(con_); });
		});
	}

	// Розбудити PS5 з режиму спокою (як програма AnyPlay): пакет WAKEUP з кредитом із ключа реєстрації.
	void wakePs5(const QJsonObject &con)
	{
		const QJsonObject h = con.value("host").toObject();
		QByteArray key = QByteArray::fromBase64(h.value("rp_regist_key").toString().toLatin1());
		const int z = key.indexOf('\0');
		if(z >= 0)
			key.truncate(z);
		bool ok = false;
		const quint64 credential = QString::fromLatin1(key).toULongLong(&ok, 16);
		QString addr = ps5_.isEmpty() ? con.value("relay").toString() : ps5_;
		if(!ok || key.size() > 8 || addr.isEmpty())
		{
			say(QStringLiteral("не можу розбудити PS5: немає ключа чи адреси"));
			return;
		}
		const QByteArray a = addr.toUtf8();
		const ChiakiTarget target = static_cast<ChiakiTarget>(h.value("target").toInt());
		ChiakiErrorCode err = chiaki_discovery_wakeup(&log_, nullptr, a.constData(), credential, chiaki_target_is_ps5(target));
		say(QStringLiteral("будимо PS5 %1: %2").arg(addr, QString::fromUtf8(chiaki_error_string(err))));
	}

	// ───────── PS5 ─────────
	void connectPs5(const QJsonObject &con)
	{
		attempt_++;
		const QJsonObject h = con.value("host").toObject();
		const QByteArray regist = QByteArray::fromBase64(h.value("rp_regist_key").toString().toLatin1());
		const QByteArray morning = QByteArray::fromBase64(h.value("rp_key").toString().toLatin1());
		const ChiakiTarget target = static_cast<ChiakiTarget>(h.value("target").toInt());
		QString addr = ps5_;
		if(addr.isEmpty())
			addr = con.value("relay").toString();
		if(addr.isEmpty() || regist.size() != CHIAKI_SESSION_AUTH_SIZE || morning.size() != 0x10)
		{
			finish(QStringLiteral("немає адреси чи ключів PS5"), true, QStringLiteral("Приставка ще не готова до гри в браузері. Напиши нам у підтримку."));
			return;
		}
		host_bytes_ = addr.toUtf8();
		ChiakiConnectInfo ci = {};
		ci.ps5 = chiaki_target_is_ps5(target);
		ci.host = host_bytes_.constData();
		memcpy(ci.regist_key, regist.constData(), CHIAKI_SESSION_AUTH_SIZE);
		memcpy(ci.morning, morning.constData(), 0x10);
		// відео не перекодовуємо: PS5 одразу дає потрібний режим, ми пересилаємо його як є
		chiaki_connect_video_profile_preset(&ci.video_profile, hd_ ? CHIAKI_VIDEO_RESOLUTION_PRESET_1080p : CHIAKI_VIDEO_RESOLUTION_PRESET_720p, CHIAKI_VIDEO_FPS_PRESET_60);
		ci.video_profile.bitrate = static_cast<unsigned>(qBound(2000, kbps_, 20000));
		ci.video_profile.codec = CHIAKI_CODEC_H264;   // браузери: H.264 є всюди, H.265 — ні
		ci.video_profile_auto_downgrade = true;
		ci.enable_keyboard = false;
		ci.enable_dualsense = false;
		ci.packet_loss_max = 0.05;
		ci.enable_idr_on_fec_failure = true;
		session_gen_.fetch_add(1);
		session_ = std::make_unique<ChiakiSession>();
		ChiakiErrorCode err = chiaki_session_init(session_.get(), &ci, &log_);
		if(err != CHIAKI_ERR_SUCCESS)
		{
			session_.reset();
			finish(QStringLiteral("chiaki_session_init: %1").arg(chiaki_error_string(err)), true, QStringLiteral("Не вдалося підключитись до приставки."));
			return;
		}
		chiaki_session_set_event_cb(session_.get(), &Host::onEvent, this);
		chiaki_session_set_video_sample_cb(session_.get(), &Host::onVideo, this);
		audio_sink_ = {};
		audio_sink_.user = this;
		audio_sink_.header_cb = &Host::onAudioHeader;
		audio_sink_.frame_cb = &Host::onAudioFrame;
		chiaki_session_set_audio_sink(session_.get(), &audio_sink_);
		err = chiaki_session_start(session_.get());
		if(err != CHIAKI_ERR_SUCCESS)
		{
			chiaki_session_fini(session_.get());
			session_.reset();
			finish(QStringLiteral("chiaki_session_start: %1").arg(chiaki_error_string(err)), true, QStringLiteral("Не вдалося підключитись до приставки."));
			return;
		}
		session_running_ = true;
		connected_at_ = nowMs();
		say(QStringLiteral("підключаюсь до PS5 %1 (%2, %3 кбіт/с)").arg(addr, hd_ ? QStringLiteral("1080p") : QStringLiteral("720p")).arg(ci.video_profile.bitrate));
		tick_timer_.start();
	}

	static void onEvent(ChiakiEvent *e, void *user)
	{
		Host *me = static_cast<Host *>(user);
		const int type = e->type;
		QString why;
		bool error = false;
		if(type == CHIAKI_EVENT_QUIT)
		{
			why = QString::fromUtf8(chiaki_quit_reason_string(e->quit.reason));
			if(e->quit.reason_str)
				why += QStringLiteral(": ") + QString::fromUtf8(e->quit.reason_str);
			error = chiaki_quit_reason_is_error(e->quit.reason);
		}
		const int gen = me->session_gen_.load();
		QMetaObject::invokeMethod(me, [me, type, why, error, gen]() {
			if(gen != me->session_gen_.load())
				return;   // 185: подія сесії, яку вже закрили (зміна якості)
			if(type == CHIAKI_EVENT_CONNECTED)
			{
				say(QStringLiteral("PS5 підключено"));
				me->ps5_connected_ = true;
				if(me->switching_)
				{
					me->switching_ = false;
					say(QStringLiteral("якість змінено: %1").arg(me->hd_ ? "1080p" : "720p"));
					QTimer::singleShot(300, me, [me]() { me->last_key_ = 0; me->requestKey("res"); });
					me->live("/api/live/state", QJsonObject{{"quality", me->hd_ ? "1080p" : "720p"}}, [](int, const QJsonObject &) {});
				}
			}
			else if(type == CHIAKI_EVENT_QUIT)
			{
				{
					std::lock_guard<std::mutex> lock(me->input_mutex_);
					me->session_running_ = false;
				}
				// PS5 ще прокидається: прибираємо сесію, будимо ще раз і пробуємо знову (кожні 8 с, до 4 спроб)
				if(!me->stopping_ && (error || me->switching_) && (!me->live_started_ || me->switching_) && me->attempt_ < 4)
				{
					say(QStringLiteral("спроба %1 не вдалась (%2), повторюю").arg(me->attempt_).arg(why));
					me->tick_timer_.stop();
					if(me->session_)
					{
						chiaki_session_join(me->session_.get());
						chiaki_session_fini(me->session_.get());
						me->session_.reset();
					}
					me->wakePs5(me->con_);
					// 185: після зміни якості приставка щойно відпустила стару сесію: пробуємо частіше
					QTimer::singleShot(me->switching_ ? 3000 : 8000, me, [me]() { if(!me->stopping_) me->connectPs5(me->con_); });
					return;
				}
				if(!me->stopping_)
					me->finish(QStringLiteral("PS5 закрила з'єднання (%1)").arg(why), error,
					           error ? QStringLiteral("Зв'язок з приставкою обірвався. Спробуй ще раз.") : QString());
			}
			else if(type == CHIAKI_EVENT_LOGIN_PIN_REQUEST)
				me->finish(QStringLiteral("PS5 просить PIN"), true, QStringLiteral("Приставка просить PIN входу. Напиши нам у підтримку."));
		}, Qt::QueuedConnection);
	}

	static bool onVideo(uint8_t *buf, size_t size, int32_t, bool, void *user)
	{
		Host *me = static_cast<Host *>(user);
		if(!buf || size < 5)
			return true;
		me->frames_in_.fetch_add(1, std::memory_order_relaxed);
		// 166: діагностика: типи NAL перших кадрів і кожного кадру, поки чекаємо ключовий
		if(me->nal_logs_.load(std::memory_order_relaxed) < 40 && (me->frames_in_.load() <= 6 || me->fwd_.waiting_key.load()))
		{
			me->nal_logs_.fetch_add(1);
			QStringList types;
			for(const auto &v : anyplaylive::splitAnnexB(buf, size, anyplaylive::Codec::H264))
				types << QString::number(v.type);
			say(QStringLiteral("кадр %1: %2 Б, NAL %3").arg(me->frames_in_.load()).arg(size).arg(types.join(',')));
		}
		const size_t at = buf[2] == 1 ? 3 : (buf[2] == 0 && buf[3] == 1 ? 4 : 0);
		if(at && at + 1 < size && anyplaylive::headerCodec(buf + at, size - at) != anyplaylive::Codec::Unknown)
		{
			anyplaylive::StreamHeader h;
			if(anyplaylive::parseHeaderSample(buf, size, &h))
			{
				{
					std::lock_guard<std::mutex> lock(me->header_mutex_);
					me->header_ = std::move(h);
				}
				me->header_gen_.fetch_add(1);
			}
		}
		if(me->fwd_on_.load(std::memory_order_acquire))
			me->fwd_.pushVideo(buf, size, anyplaylive::nowUs());
		return true;
	}
	static void onAudioHeader(ChiakiAudioHeader *h, void *user)
	{
		Host *me = static_cast<Host *>(user);
		if(h->frame_size && h->rate)
			me->audio_frame_.store(static_cast<unsigned>(static_cast<uint64_t>(h->frame_size) * 48000 / h->rate));
		say(QStringLiteral("звук гри: %1 кан., %2 Гц, %3 на пакет").arg(h->channels).arg(h->rate).arg(h->frame_size));
	}
	static void onAudioFrame(uint8_t *buf, size_t size, void *user)
	{
		Host *me = static_cast<Host *>(user);
		if(me->fwd_on_.load(std::memory_order_acquire))
			me->fwd_.pushAudio(buf, size, me->audio_frame_.load(std::memory_order_relaxed));
	}

	anyplaylive::StreamHeader header()
	{
		std::lock_guard<std::mutex> lock(header_mutex_);
		return header_;
	}

	// ───────── щосекунди: стан гри, кімната ─────────
	void tick()
	{
		if(stopping_)
			return;
		const qint64 t = nowMs();
		if(!live_started_ && session_running_ && header().valid())
		{
			live_started_ = true;
			beginLive();
		}
		if(switching_ && t - switch_at_ > 60000)
		{
			finish(QStringLiteral("за 60 с приставка не повернулась після зміни якості"), true, QStringLiteral("Не вдалося змінити якість. Відкрий гру ще раз."));
			return;
		}
		if(!live_started_ && t - connected_at_ > 45000)
		{
			finish(QStringLiteral("за 45 с від PS5 не прийшло картинки"), true, QStringLiteral("Приставка не відповідає. Можливо, вона вимкнена. Спробуй ще раз за хвилину."));
			return;
		}
		if(is_live_)
		{
			if(t - last_stats_ > 10000)
			{
				last_stats_ = t;
				say(QStringLiteral("кадри: з PS5 %1, у пересилання %2, надіслано %3, пропущено %4, ключових %5, чекаю ключовий %6, відео в мережу %7 КБ")
				        .arg(frames_in_.load()).arg(fwd_.frames_in.load()).arg(fwd_.frames_sent.load())
				        .arg(fwd_.frames_skipped.load()).arg(fwd_.keyframes.load()).arg(fwd_.waiting_key.load() ? "так" : "ні")
				        .arg(peer_ ? peer_->videoBytesSent() / 1024 : -1));
				say(QStringLiteral("керування: прийнято пакетів %1, керує учасник %2 (покоління %3)").arg(inputs_.load()).arg(control_member_).arg(control_gen_.load()));
				if(const auto d = direct())
					say(QStringLiteral("напряму %1: %2, туди-назад %3 мс, втрати %4 %, надіслано %5 КБ, SFU %6").arg(d->id)
					        .arg(d->connected.load() ? "з'єднано" : "з'єднуємось").arg(d->peer->rttMs()).arg(d->peer->lossPercent())
					        .arg(d->peer->videoBytesSent() / 1024).arg(sfu_full_.load() ? "теж" : "пауза"));
			}
			pollRoom();
			if(t - last_report_ > 2000)   // 185: частіше, щоб зміна якості з меню доходила за 1–2 с
			{
				last_report_ = t;
				report(QStringLiteral("live"));
			}
			if(t - last_beat_ > 30000)
			{
				last_beat_ = t;
				http(QStringLiteral("/api/app/heartbeat"), QJsonObject{{"streaming", true}, {"platform", "webhost"}, {"build", kBuild}},
				     [](int, const QJsonObject &) {});
			}
			// клієнт пішов: нікого в кімнаті 3 хв — звільняємо приставку
			if(t - last_viewer_ > 180000)
				finish(QStringLiteral("у кімнаті нікого 3 хв"), false);
		}
	}

	// ───────── трансляція (кімната + SFU) ─────────
	void beginLive()
	{
		QJsonObject b{{"quality", hd_ ? "1080p" : "720p"}, {"gameAudio", true}, {"access", "link"}, {"webplay", true}, {"jobId", job_id_}};
		http(QStringLiteral("/api/live/start"), b, [this](int st, const QJsonObject &o) {
			if(stopping_)
				return;
			member_token_ = o.value("token").toString();
			if(st != 200 || member_token_.isEmpty())
			{
				finish(QStringLiteral("live/start: %1 %2").arg(st).arg(o.value("error").toString()), true, QStringLiteral("Сервер трансляцій не відповів. Спробуй ще раз."));
				return;
			}
			room_code_ = o.value("room").toObject().value("code").toString();
			last_viewer_ = nowMs();
			say(QStringLiteral("кімната %1").arg(room_code_));
			publish();
		});
	}

	void publish()
	{
		live("/api/live/sfu/session", QJsonObject(), [this](int st, const QJsonObject &o) {
			if(stopping_)
				return;
			const QString sid = o.value("sessionId").toString();
			if(st != 200 || sid.isEmpty())
			{
				finish(QStringLiteral("sfu/session %1").arg(st), true, QStringLiteral("Сервер трансляцій не відповів. Спробуй ще раз."));
				return;
			}
			std::vector<std::string> ice;
			for(const QJsonValue &v : o.value("iceServers").toArray())
			{
				const QJsonValue u = v.toObject().value("urls");
				if(u.isArray())
					for(const QJsonValue &x : u.toArray())
						ice.push_back(x.toString().toStdString());
				else if(u.isString())
					ice.push_back(u.toString().toStdString());
			}
			if(ice.empty())
				ice.push_back("stun:stun.cloudflare.com:3478");
			ice_ = ice;
			const anyplaylive::StreamHeader hdr = header();
			QPointer<Host> self(this);
			auto post = [self](std::function<void(Host *)> f) {
				QMetaObject::invokeMethod(QCoreApplication::instance(), [self, f]() { if(self) f(self.data()); }, Qt::QueuedConnection);
			};
			anyplaylive::Peer::Callbacks cb;
			cb.state = [post](const std::string &s) {
				const QString st = QString::fromStdString(s);
				post([st](Host *me) {
					say(QStringLiteral("SFU: %1").arg(st));
					if((st == QLatin1String("failed") || st == QLatin1String("closed")) && me->is_live_ && !me->stopping_)
						me->finish(QStringLiteral("з'єднання з SFU обірвалось"), true, QStringLiteral("Зв'язок обірвався. Відкрий гру ще раз."));
				});
			};
			cb.gathered = [post]() { post([](Host *me) { me->onGathered(); }); };
			cb.keyframe = [post]() { post([](Host *me) { if(me->sfu_full_.load()) me->requestKey("pli"); }); };
			cb.binary = [this](int id, const uint8_t *d, size_t n) {
				if(id == input_channel_.load())
					onInput(d, n);   // з потоку libdatachannel: лише стан контролера під м'ютексом
			};
			cb.channelState = [post](int id, bool open) {
				post([id, open](Host *me) {
					say(QStringLiteral("канал %1 %2").arg(id).arg(open ? "відкрито" : "закрито"));
					if(open && id == me->input_channel_.load())
						me->sendHello();
				});
			};
			anyplaylive::Peer::Options po;
			po.paceStepMs = 2;   // 192: кадр не чекає зайвих мілісекунд перед відправленням
			peer_ = std::make_unique<anyplaylive::Peer>(cb, po);
			std::string err;
			if(!peer_->create(ice, &err))
			{
				finish(QStringLiteral("peer: %1").arg(QString::fromStdString(err)), true, QStringLiteral("Не вдалося підготувати з'єднання."));
				return;
			}
			const int pace = qBound(3000, qMax(kbps_, 12000) * 2, 30000);   // 185: з запасом на 1080p (якість можна змінити посеред гри)
			peer_->addVideo(kTrackVideo, hdr.codec, anyplaylive::sdpFmtp(hdr.codec, hdr.annexB), pace);
			peer_->addAudio(kTrackGame, 2);
			anyplaylive::Peer *peer = peer_.get();
			fwd_.setPaceKbps(pace);
			fwd_.start(hdr.codec, hdr,
				[this, peer](const std::vector<uint8_t> &au, bool key, int64_t us) { videoOut(peer, au, key, us); },
				[this, peer](const uint8_t *d, size_t n, uint32_t samples) {
					peer->sendAudio(kTrackGame, d, n, static_cast<int>(samples));
					const auto link = direct();
					if(link && link->connected.load())
						link->peer->sendAudio(kTrackGame, d, n, static_cast<int>(samples));
				},
				[post](const char *why) { const QByteArray w(why); post([w](Host *me) { me->requestKey(w.constData()); }); });
			fwd_.setVideoOn(false);
			gathered_sent_ = false;
			peer_->makeOffer(true);
			QTimer::singleShot(2500, this, [this]() { onGathered(); });   // STUN може мовчати: шлемо, що є
		});
	}

	void onGathered()
	{
		if(gathered_sent_ || !peer_ || stopping_)
			return;
		gathered_sent_ = true;
		QJsonArray tracks;
		for(const char *n : { kTrackVideo, kTrackGame })
			tracks.append(QJsonObject{{"location", "local"}, {"mid", QString::fromLatin1(n)}, {"trackName", QString::fromLatin1(n)}});
		QJsonObject b{{"sessionDescription", QJsonObject{{"type", "offer"}, {"sdp", QString::fromStdString(peer_->localSdp())}}}, {"tracks", tracks}};
		live("/api/live/sfu/tracks", b, [this](int st, const QJsonObject &o) {
			if(stopping_ || !peer_)
				return;
			const QJsonObject a = o.value("sessionDescription").toObject();
			std::string err;
			if(st != 200 || a.value("type").toString() != QLatin1String("answer") || !peer_->applyAnswer(a.value("sdp").toString().toStdString(), &err))
			{
				finish(QStringLiteral("sfu/tracks: %1 %2").arg(st).arg(QString::fromStdString(err)), true, QStringLiteral("Сервер трансляцій не прийняв відео."));
				return;
			}
			waitConnected(150);
		});
	}

	void waitConnected(int left)
	{
		if(stopping_ || !peer_)
			return;
		if(peer_->connected())
		{
			openChannels();
			return;
		}
		if(left <= 0)
		{
			finish(QStringLiteral("SFU не з'єдналось за 15 с"), true, QStringLiteral("Не вдалося з'єднатися з сервером трансляцій."));
			return;
		}
		QTimer::singleShot(100, this, [this, left]() { waitConnected(left - 1); });
	}

	void openChannels()
	{
		QJsonArray ch{ QJsonObject{{"location", "local"}, {"dataChannelName", "input"}}, QJsonObject{{"location", "local"}, {"dataChannelName", "events"}} };
		live("/api/live/sfu/datachannels/new", QJsonObject{{"dataChannels", ch}}, [this](int st, const QJsonObject &o) {
			if(stopping_ || !peer_)
				return;
			int in = -1, ev = -1;
			for(const QJsonValue &v : o.value("dataChannels").toArray())
			{
				const QJsonObject c = v.toObject();
				if(c.contains("errorCode") || !c.contains("id"))
					continue;
				if(c.value("dataChannelName").toString() == QLatin1String("input"))
					in = c.value("id").toInt(-1);
				else if(c.value("dataChannelName").toString() == QLatin1String("events"))
					ev = c.value("id").toInt(-1);
			}
			const QJsonObject pol = o.value("policy").toObject().value("input").toObject();
			if(st != 200 || in < 0 || ev < 0 || !peer_->openChannel(in, "input", pol.value("ordered").toBool(false), pol.value("maxRetransmits").toInt(0))
				|| !peer_->openChannel(ev, "events", true, -1))
			{
				finish(QStringLiteral("datachannels: %1").arg(st), true, QStringLiteral("Сервер трансляцій не відкрив канал керування."));
				return;
			}
			input_channel_.store(in);
			events_channel_ = ev;
			goLive();
		});
	}

	void goLive()
	{
		is_live_ = true;
		fwd_.setAudioOn(true);
		fwd_on_.store(true, std::memory_order_release);
		fwd_.waitKey("live");
		fwd_.setVideoOn(true);
		requestKey("start");
		input_timer_.start();
		live("/api/live/state", QJsonObject{{"paused", false}, {"muted", true}}, [](int, const QJsonObject &) {});
		report(QStringLiteral("live"));
		say(QStringLiteral("в ефірі, кімната %1").arg(room_code_));
		pollRoom();
		directPoll();
	}

	// ───────── пряме з'єднання з клієнтом (192) ─────────
	// Сторінка клієнта просить сервер бота (/api/webplay/direct/start), сервер передає прохання сюди (довгий запит
	// /api/webplay/host/direct). Ми робимо offer, сторінка відповідає, і ті самі кадри та звук ідуть їй напряму з Варшави:
	// без Cloudflare по дорозі й без запасу кадрів у браузері (Peer::Options::lowDelay). Сервер має публічну адресу, тож
	// здебільшого вистачає STUN. Не вийшло чи обірвалось — сторінка сама вертається на шлях через SFU.
	struct Direct
	{
		qint64 id = 0;
		std::unique_ptr<anyplaylive::Peer> peer;
		std::atomic<bool> connected{false};
		std::atomic<bool> need_key{true};    // перший кадр — лише ключовий
		std::atomic<qint64> seen{0};         // коли сторінка востаннє підтвердила, що показує пряму картинку
		bool offered = false;
	};
	std::shared_ptr<Direct> direct()
	{
		std::lock_guard<std::mutex> lock(direct_mutex_);
		return direct_;
	}
	void setDirect(std::shared_ptr<Direct> d)
	{
		std::shared_ptr<Direct> old;
		{
			std::lock_guard<std::mutex> lock(direct_mutex_);
			old = std::move(direct_);
			direct_ = std::move(d);
		}
		if(old)
		{
			old->connected.store(false);
			QTimer::singleShot(500, this, [old]() {});   // закриваємо трохи згодом: «bye» ще має дійти до сторінки
		}
	}

	// потік пересилання: кадр обом шляхам. Поки клієнт дивиться напряму, а глядачів немає, у SFU йдуть лише параметри
	// відео раз на секунду (щоб Cloudflare не прибрав трек): трафік сервера не подвоюється
	void videoOut(anyplaylive::Peer *sfu, const std::vector<uint8_t> &au, bool key, int64_t us)
	{
		const auto d = direct();
		if(d && d->connected.load() && (key || !d->need_key.load()))
		{
			d->need_key.store(false);
			d->peer->sendVideo(au, us);
		}
		if(sfu_full_.load())
		{
			if(key || !sfu_need_key_.load())
			{
				sfu_need_key_.store(false);
				sfu->sendVideo(au, us);
			}
		}
		else if(us - sfu_alive_us_ > 1000000)
		{
			sfu_alive_us_ = us;
			std::vector<uint8_t> sets;
			const anyplaylive::StreamHeader h = header();
			for(const auto &v : anyplaylive::splitAnnexB(h.annexB.data(), h.annexB.size(), h.codec))
			{
				const uint32_t n = qToBigEndian(static_cast<uint32_t>(v.size));
				const uint8_t *p = reinterpret_cast<const uint8_t *>(&n);
				sets.insert(sets.end(), p, p + 4);
				sets.insert(sets.end(), v.data, v.data + v.size);
			}
			if(!sets.empty())
				sfu->sendVideo(sets, us);
		}
	}

	// чи потрібне зараз відео в SFU: глядачі в кімнаті або клієнт не дивиться напряму
	void directWatch()
	{
		const auto d = direct();
		const bool shown = d && d->connected.load() && nowMs() - d->seen.load() < kDirectSilentMs;
		const bool full = !shown || others_;
		if(full != sfu_full_.load())
		{
			say(QStringLiteral("відео через SFU: %1").arg(full ? (shown ? "так (є глядачі)" : "так") : "пауза, клієнт дивиться напряму"));
			if(full)
				sfu_need_key_.store(true);
			sfu_full_.store(full);
		}
		if((full && sfu_need_key_.load()) || (d && d->connected.load() && d->need_key.load()))
			requestKey("resume");
	}

	void directPoll()
	{
		if(direct_polling_ || direct_off_ || stopping_ || !is_live_)
			return;
		direct_polling_ = true;
		const qint64 job = job_id_;
		http(QStringLiteral("/api/webplay/host/direct"), QJsonObject{{"key", key_}, {"jobId", job}}, [this, job](int st, const QJsonObject &o) {
			direct_polling_ = false;
			if(stopping_ || !is_live_)
				return;
			if(st == 404 || st == 405)
			{
				direct_off_ = true;   // бот старіший за 192: граємо лише через SFU
				say(QStringLiteral("сервер не вміє прямого з'єднання"));
				return;
			}
			if(job == job_id_)
				for(const QJsonValue &v : o.value("items").toArray())
					directItem(v.toObject());
			QTimer::singleShot(st == 200 ? 0 : 3000, this, [this]() { directPoll(); });
		}, false, false);
	}

	void directItem(const QJsonObject &o)
	{
		const qint64 id = o.value("id").toVariant().toLongLong();
		const QString kind = o.value("kind").toString();
		if(kind == QLatin1String("start"))
		{
			directStart(id);
			return;
		}
		const auto d = direct();
		if(!d || d->id != id)
			return;
		if(kind == QLatin1String("stop"))
		{
			say(QStringLiteral("напряму %1: сторінка вернулась на SFU").arg(id));
			setDirect(nullptr);
			directWatch();
		}
		else if(kind == QLatin1String("answer"))
		{
			std::string err;
			if(!d->peer->applyAnswer(o.value("sdp").toString().toStdString(), &err))
			{
				say(QStringLiteral("напряму %1: відповідь не підійшла: %2").arg(id).arg(QString::fromStdString(err)));
				setDirect(nullptr);
			}
		}
	}

	void directStart(qint64 id)
	{
		const anyplaylive::StreamHeader hdr = header();
		if(!hdr.valid())
			return;
		say(QStringLiteral("напряму %1: готую з'єднання").arg(id));
		QPointer<Host> self(this);
		// події старого з'єднання, яке вже замінили, відсікає id
		auto post = [self, id](std::function<void(Host *, Direct *)> f) {
			QMetaObject::invokeMethod(QCoreApplication::instance(), [self, id, f]() {
				if(!self)
					return;
				const auto d = self->direct();
				if(d && d->id == id)
					f(self.data(), d.get());
			}, Qt::QueuedConnection);
		};
		auto d = std::make_shared<Direct>();
		d->id = id;
		anyplaylive::Peer::Callbacks cb;
		cb.state = [post](const std::string &s) {
			const QString st = QString::fromStdString(s);
			post([st](Host *me, Direct *link) {
				say(QStringLiteral("напряму %1: %2").arg(link->id).arg(st));
				link->connected.store(st == QLatin1String("connected"));
				if(st == QLatin1String("connected"))
				{
					link->need_key.store(true);
					me->requestKey("direct");
				}
				else if(st == QLatin1String("failed") || st == QLatin1String("closed"))
					me->setDirect(nullptr);
				me->directWatch();
			});
		};
		cb.gathered = [post]() { post([](Host *me, Direct *link) { me->directOffer(link); }); };
		cb.keyframe = [post]() { post([](Host *me, Direct *) { me->requestKey("pli-direct"); }); };
		cb.binary = [this](int ch, const uint8_t *data, size_t n) {
			if(ch == kDirectInput)
				onInput(data, n);
		};
		std::weak_ptr<Direct> weak = d;
		cb.message = [weak](int ch, const std::string &) {
			if(ch == kDirectEvents)
				if(const auto link = weak.lock())
					link->seen.store(nowMs());
		};
		cb.channelState = [post](int ch, bool open) {
			post([ch, open](Host *me, Direct *) {
				if(open && ch == kDirectInput)
					me->sendHello();
			});
		};
		anyplaylive::Peer::Options po;
		po.lowDelay = true;
		po.paceStepMs = 1;
		po.portBegin = kDirectPortBegin;
		po.portEnd = kDirectPortEnd;
		d->peer = std::make_unique<anyplaylive::Peer>(cb, po);
		std::string err;
		if(!d->peer->create(ice_, &err))
		{
			say(QStringLiteral("напряму %1: %2").arg(id).arg(QString::fromStdString(err)));
			return;
		}
		// швидше за звичайний пейсер: кадр 720p виходить за 2–3 мс, а не розтягується на весь проміжок між кадрами
		d->peer->addVideo(kTrackVideo, hdr.codec, anyplaylive::sdpFmtp(hdr.codec, hdr.annexB), 50000);
		d->peer->addAudio(kTrackGame, 2);
		d->peer->openChannel(kDirectInput, "input", false, 0);
		d->peer->openChannel(kDirectEvents, "events", true, -1);
		setDirect(d);
		d->peer->makeOffer(false);
		QTimer::singleShot(1500, this, [this, id]() {   // STUN може мовчати: шлемо, що є
			const auto link = direct();
			if(link && link->id == id)
				directOffer(link.get());
		});
	}

	void directOffer(Direct *link)
	{
		if(link->offered || stopping_)
			return;
		link->offered = true;
		// внутрішні адреси сервера браузеру ні до чого, якщо відома зовнішня
		QStringList lines = QString::fromStdString(link->peer->localSdp()).split(QStringLiteral("\r\n"));
		bool external = false;
		for(const QString &l : lines)
			external = external || (l.startsWith(QLatin1String("a=candidate:")) && l.contains(QLatin1String(" typ srflx")));
		if(external)
			lines.erase(std::remove_if(lines.begin(), lines.end(), [](const QString &l) {
				return l.startsWith(QLatin1String("a=candidate:")) && l.contains(QLatin1String(" typ host"));
			}), lines.end());
		else
			say(QStringLiteral("напряму %1: STUN не дав зовнішньої адреси").arg(link->id));
		QJsonObject b{{"key", key_}, {"jobId", job_id_}, {"id", link->id}, {"sdp", lines.join(QStringLiteral("\r\n"))}};
		http(QStringLiteral("/api/webplay/host/direct/offer"), b, nullptr, false, false);
	}

	void requestKey(const char *why)
	{
		if(!session_ || !session_running_)
			return;
		const qint64 t = nowMs();
		if(t - last_key_ < kKeyMinGapMs)
		{
			// 192: прохання не губимо: інакше після втрати картинка стояла б, доки браузер не попросить ще раз
			if(!key_later_)
			{
				key_later_ = true;
				const QByteArray w(why);
				QTimer::singleShot(static_cast<int>(kKeyMinGapMs - (t - last_key_)) + 5, this, [this, w]() {
					key_later_ = false;
					requestKey(w.constData());
				});
			}
			return;
		}
		last_key_ = t;
		say(QStringLiteral("ключовий кадр: %1").arg(QString::fromLatin1(why)));
		chiaki_session_request_idr(session_.get());
	}

	void pollRoom()
	{
		if(room_polling_ || member_token_.isEmpty())
			return;
		room_polling_ = true;
		live("/api/live/poll", QJsonObject{{"after", 1000000000000LL}}, [this](int st, const QJsonObject &o) {
			room_polling_ = false;
			if(stopping_)
				return;
			if(st == 410 || st == 401)
			{
				finish(QStringLiteral("кімнату закрито"), false);
				return;
			}
			if(st != 200)
				return;
			int viewers = 0;
			for(const QJsonValue &v : o.value("members").toArray())
				if(!v.toObject().value("player").toBool())
					viewers++;
			if(viewers)
				last_viewer_ = nowMs();
			if(others_ != (viewers > 1))   // 192: крім самого клієнта, хтось ще дивиться (друг, підтримка)
			{
				others_ = viewers > 1;
				directWatch();
			}
			const QJsonValue cv = o.value("control");
			const qint64 ctl = cv.isObject() ? cv.toObject().value("memberId").toVariant().toLongLong() : 0;
			const quint32 gen = static_cast<quint32>(o.value("controlGen").toVariant().toLongLong());
			if(ctl != control_member_ || gen != control_gen_.load())
			{
				control_member_ = ctl;
				control_gen_.store(gen);
				{
					std::lock_guard<std::mutex> lock(input_mutex_);
					seq_valid_ = false;
				}
				releaseInput();
				say(QStringLiteral("керує учасник %1 (покоління %2)").arg(ctl).arg(gen));
				if(ctl)
				{
					hello_timer_.start();
					sendHello();
				}
				else
					hello_timer_.stop();
				tell(false, QJsonObject{{"t", "control"}, {"memberId", ctl}, {"gen", static_cast<qint64>(gen)}});
			}
		});
	}

	void sendHello()
	{
		if(!control_member_ || !peer_ || input_channel_.load() < 0)
			return;
		if(nowMs() - last_input_.load() < 2000)
		{
			hello_timer_.stop();   // ввід іде: привітання більше не треба
			return;
		}
		tell(true, QJsonObject{{"t", "hello"}, {"gen", static_cast<qint64>(control_gen_.load())}});
	}

	// з потоку libdatachannel
	void onInput(const uint8_t *d, size_t n)
	{
		if(n != static_cast<size_t>(kInputPacketSize) || d[0] != kInputMagic || d[1] != kInputVersion || !session_running_)
			return;
		const quint16 seq = qFromLittleEndian<quint16>(d + 2);
		const quint32 gen = qFromLittleEndian<quint32>(d + 4);
		if(gen != control_gen_.load())
			return;
		std::lock_guard<std::mutex> lock(input_mutex_);
		if(!session_running_ || !session_)
			return;   // 185: сесію щойно закрили (зміна якості)
		if(seq_valid_ && static_cast<qint16>(seq - seq_) <= 0)
			return;
		seq_ = seq;
		seq_valid_ = true;
		const quint16 flags = qFromLittleEndian<quint16>(d + 22);
		ChiakiControllerState st;
		chiaki_controller_state_set_idle(&st);
		if(!(flags & 1))
		{
			// 183: кнопка PS теж іде на приставку: у грі в браузері керує сам клієнт своєї броні (як у програмі на телефоні)
			st.buttons = qFromLittleEndian<quint32>(d + 8) & 0xffffu;
			st.left_x = qFromLittleEndian<qint16>(d + 12);
			st.left_y = qFromLittleEndian<qint16>(d + 14);
			st.right_x = qFromLittleEndian<qint16>(d + 16);
			st.right_y = qFromLittleEndian<qint16>(d + 18);
			st.l2_state = d[20];
			st.r2_state = d[21];
		}
		last_input_.store(nowMs());
		inputs_.fetch_add(1, std::memory_order_relaxed);
		if(memcmp(&st, &state_, sizeof(st)) != 0)
		{
			state_ = st;
			chiaki_session_set_controller_state(session_.get(), &state_);
		}
	}

	void inputWatch()
	{
		// від клієнта нічого 0,5 с (вкладку сховали, обрив): відпустити все, щоб персонаж не біг сам
		if(nowMs() - last_input_.load() > kInputStaleMs)
			releaseInput();
		directWatch();
	}

	void releaseInput()
	{
		std::lock_guard<std::mutex> lock(input_mutex_);
		ChiakiControllerState idle;
		chiaki_controller_state_set_idle(&idle);
		if(memcmp(&idle, &state_, sizeof(idle)) == 0 || !session_ || !session_running_)
			return;
		state_ = idle;
		chiaki_session_set_controller_state(session_.get(), &state_);
	}

	// ───────── кінець ─────────
	void finish(const QString &why, bool error, const QString &clientText = QString())
	{
		if(stopping_)
			return;
		stopping_ = true;
		say(QStringLiteral("кінець: %1").arg(why));
		const qint64 job = job_id_;
		const QString token = member_token_;
		tick_timer_.stop();
		input_timer_.stop();
		hello_timer_.stop();
		fwd_on_.store(false, std::memory_order_release);
		tell(false, QJsonObject{{"t", "bye"}});
		fwd_.stop();
		setDirect(nullptr);
		if(peer_)
			peer_->close();
		peer_.reset();
		if(session_)
		{
			if(session_running_)
				chiaki_session_stop(session_.get());
			chiaki_session_join(session_.get());
			chiaki_session_fini(session_.get());
			session_.reset();
		}
		session_running_ = false;
		auto done = [this]() {
			job_id_ = 0;
			device_token_.clear();
			member_token_.clear();
			room_code_.clear();
			input_channel_.store(-1);
			events_channel_ = -1;
			control_member_ = 0;
			control_gen_.store(0);
			is_live_ = live_started_ = ps5_connected_ = switching_ = false;
			others_ = direct_off_ = false;
			sfu_full_.store(true);
			sfu_need_key_.store(false);
			{
				std::lock_guard<std::mutex> lock(header_mutex_);
				header_ = anyplaylive::StreamHeader();
			}
			chiaki_controller_state_set_idle(&state_);
			stopping_ = false;
			say(QStringLiteral("готовий до нового завдання"));
		};
		// сервер: стан завдання (і кімнату закриваємо), потім прибираємо
		QJsonObject b{{"key", key_}, {"jobId", job}, {"state", error ? "error" : "ended"}, {"text", clientText.isEmpty() ? why : clientText}, {"code", room_code_}};
		auto after_state = [this, token, done](int, const QJsonObject &) {
			if(token.isEmpty())
			{
				done();
				return;
			}
			http(QStringLiteral("/api/live/stop"), QJsonObject{{"token", token}}, [done](int, const QJsonObject &) { done(); }, false, false);
		};
		if(job > 0)
			http(QStringLiteral("/api/webplay/host/state"), b, after_state, false, false);
		else
			after_state(0, QJsonObject());
	}

	QString server_, key_, ps5_;
	QNetworkAccessManager nam_;
	ChiakiLog log_;
	QJsonObject con_;
	int attempt_ = 0;
	QTimer poll_timer_, tick_timer_, input_timer_, hello_timer_, log_timer_, game_timer_;
	QUdpSocket game_sock_;
	QJsonObject game_;
	qint64 game_at_ = 0;
	bool polling_ = false, room_polling_ = false, stopping_ = false;
	qint64 job_id_ = 0;
	QString device_token_, member_token_, room_code_;
	int kbps_ = 6000;
	bool hd_ = false;
	bool switching_ = false;   // 185: міняємо якість: стара сесія PS5 закрита, нова підключається, кімната лишається
	qint64 switch_at_ = 0;
	std::atomic<int> session_gen_{0};
	QByteArray host_bytes_;
	std::unique_ptr<ChiakiSession> session_;
	ChiakiAudioSink audio_sink_ = {};
	std::atomic<bool> session_running_{false};
	bool ps5_connected_ = false, live_started_ = false, is_live_ = false, gathered_sent_ = false;
	qint64 connected_at_ = 0, last_stats_ = 0, last_report_ = 0, last_beat_ = 0, last_viewer_ = 0, last_key_ = 0;
	std::mutex header_mutex_;
	anyplaylive::StreamHeader header_;
	std::atomic<int> header_gen_{0};
	std::atomic<int> frames_in_{0};
	std::atomic<int> nal_logs_{0};
	std::atomic<unsigned> audio_frame_{480};
	anyplaylive::Forwarder fwd_;
	std::atomic<bool> fwd_on_{false};
	std::unique_ptr<anyplaylive::Peer> peer_;
	// 192: пряме з'єднання з клієнтом
	std::vector<std::string> ice_;
	std::mutex direct_mutex_;
	std::shared_ptr<Direct> direct_;
	bool direct_polling_ = false, direct_off_ = false;
	bool others_ = false;                    // у кімнаті є ще хтось, крім клієнта
	bool key_later_ = false;
	std::atomic<bool> sfu_full_{true};       // відео йде й у SFU
	std::atomic<bool> sfu_need_key_{false};  // у SFU — знову з ключового кадру
	int64_t sfu_alive_us_ = 0;               // лише потік пересилання
	std::atomic<int> input_channel_{-1};
	int events_channel_ = -1;
	qint64 control_member_ = 0;
	std::atomic<quint32> control_gen_{0};
	std::mutex input_mutex_;
	bool seq_valid_ = false;
	quint16 seq_ = 0;
	ChiakiControllerState state_ = {};
	std::atomic<qint64> last_input_{0};
	std::atomic<quint64> inputs_{0};   // 183: скільки пакетів керування прийнято (діагностика в журналі)
};

int main(int argc, char **argv)
{
	QCoreApplication app(argc, argv);
	QCoreApplication::setApplicationName("anyplay-webhost");
	QCommandLineParser p;
	p.addHelpOption();
	p.addOption({ "server", "Адреса сервера бота", "url", qEnvironmentVariable("ANYPLAY_SERVER", "https://34-123-25-16.sslip.io") });
	p.addOption({ "key", "Ключ хоста (з CRM)", "key", qEnvironmentVariable("ANYPLAY_HOST_KEY") });
	p.addOption({ "ps5", "Адреса PS5 у мережі (через WireGuard)", "addr", qEnvironmentVariable("ANYPLAY_PS5") });
	p.process(app);
	if(p.value("key").isEmpty())
	{
		fprintf(stderr, "немає ключа хоста: --key або ANYPLAY_HOST_KEY\n");
		return 2;
	}
	Host host(p.value("server"), p.value("key"), p.value("ps5"));
	host.start();
	return app.exec();
}
