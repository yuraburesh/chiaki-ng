#include "anyplayroute.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QSettings>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLoggingCategory>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPainter>
#include <QPointer>
#include <QStandardPaths>
#include <QThreadPool>
#include <QTimer>
#include <QUrl>

#include <cmath>
#include <memory>

Q_LOGGING_CATEGORY(apRoute, "chiaki.gui.anyplay-route", QtInfoMsg)

// типові значення; сервер може перекрити будь-яке (route.json)
static QJsonObject Defaults()
{
	return QJsonObject{
		{"enabled", true},
		{"tiles", "https://tile.gta6map.io/day-20261119/{z}/{x}/{y}.jpg"},
		{"tile_z", 1}, {"tile_units", 16},
		{"origin", QJsonArray{-16384, 16384}},
		{"extent", QJsonArray{-12032, -10112, 5120, 12032}},
		// 195: за кадрами з гри 23.12 (вода b - r ≈ 100..120, будинки ≈ 50; хибні збіги в 3D 0,55..0,72)
		{"water_br", 80}, {"water_bg", 10}, {"dark", 70},
		{"roi", QJsonArray{0.05, 0.09, 1.0, 0.97}},
		{"scale_min", 4}, {"scale_max", 48}, {"scales", 26}, {"min_score", 0.8},
		{"min_water", 0.03}, {"max_water", 0.97},
		{"open", "TOUCHPAD"}, {"open_wait_ms", 2200}, {"open_poll_ms", 250}, {"open_tries", 2}, {"mark", "CROSS"}, {"close", "MOON"}, {"close_presses", 1},
		// карта в грі відкривається дуже близько й у 3D (нахилена): спершу віддалити (L2), а якщо не впізнали —
		// перемкнути на «2D-вид» (R3); у кінці наблизити (R2) і довести курсор точніше
		// 195.1 (Юрій: «10–20 секунд дуже довго»): коротші паузи, швидкість курсора запам'ятовується між маршрутами
		{"zoom_out_ms", 1600}, {"zoom_more_ms", 1200}, {"zoom_wait_ms", 300}, {"view", "R3"}, {"view_wait_ms", 600},
		{"zoom_in_ms", 900}, {"fine_scale", 5}, {"mark_units", 25}, {"mark_wait_ms", 450},
		{"cursor", QJsonArray{0.5, 0.5}},        // де курсор гри на кадрі (частки): посередині, карта їде під ним
		{"tolerance_px", 5},                     // наскільки близько до місця (точки кадру висотою 1080)
		{"push", 1.0}, {"push_min", 0.3}, {"move_ms", 180}, {"min_move_ms", 35}, {"max_move_ms", 2500},
		{"settle_ms", 150}, {"max_moves", 40}, {"save_frames", true}
	};
}

AnyPlayRoute::AnyPlayRoute(QObject *parent)
	: QObject(parent)
{
	net = new QNetworkAccessManager(this);
	timer = new QTimer(this);
	timer->setSingleShot(true);
	connect(timer, &QTimer::timeout, this, &AnyPlayRoute::Tick);
	chiaki_controller_state_set_idle(&pad);
	cfg = Defaults();
}

QString AnyPlayRoute::Dir() const
{
	return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/anyplay-route");
}

uint32_t AnyPlayRoute::Button(const QString &name) const
{
	static const QHash<QString, uint32_t> map = {
		{"CROSS", CHIAKI_CONTROLLER_BUTTON_CROSS}, {"MOON", CHIAKI_CONTROLLER_BUTTON_MOON},
		{"BOX", CHIAKI_CONTROLLER_BUTTON_BOX}, {"PYRAMID", CHIAKI_CONTROLLER_BUTTON_PYRAMID},
		{"OPTIONS", CHIAKI_CONTROLLER_BUTTON_OPTIONS}, {"TOUCHPAD", CHIAKI_CONTROLLER_BUTTON_TOUCHPAD},
		{"L3", CHIAKI_CONTROLLER_BUTTON_L3}, {"R3", CHIAKI_CONTROLLER_BUTTON_R3},
	};
	return map.value(name.toUpper(), 0);
}

void AnyPlayRoute::Start(double x, double y, const QString &name, const QString &server)
{
	if(Busy())
		return;
	tx = x;
	ty = y;
	place = name;
	fit = APMapFit();
	attempts = moves = stuck = frames_saved = 0;
	last_err = 1e9;
	last_ex = last_ey = 0;
	last_ms = 0;
	rate = 0;   // швидкість з минулого маршруту — у Ready, коли відомо push з route.json
	last_full = true;
	frame_wanted = false;
	map_seen = view_toggled = zoomed_more = fine = false;
	opens = lost = 0;
	fine_from = 0;
	late_map = false;
	if(pad.buttons || pad.l2_state || pad.r2_state)
		Release();        // минулий маршрут ще тримає кнопку (закриває карту)
	else
		pad_gen++;        // відкладені натискання минулого маршруту більше не спрацюють
	since.start();
	run_dir = Dir() + QStringLiteral("/") + QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss"));
	qCInfo(apRoute).noquote() << "[anyplay-route] start" << name << x << y;
	emit Status(name.isEmpty() ? tr("Прокладаю маршрут. Кілька секунд не чіпай джойстик.")
	                           : tr("Прокладаю маршрут: %1. Кілька секунд не чіпай джойстик.").arg(name), false);
	step = Step::Prepare;
	params_ok = false;
	LoadParams(server);   // далі LoadReference (плитки з route.json), потім Ready
	timer->start(20000);  // запасний вихід: щось не завантажилось
}

void AnyPlayRoute::LoadParams(const QString &server)
{
	QUrl url(server + QStringLiteral("/app/gta6map/route.json"));
	QNetworkRequest req(url);
	req.setTransferTimeout(4000);
	QNetworkReply *r = net->get(req);
	connect(r, &QNetworkReply::finished, this, [this, r]() {
		r->deleteLater();
		QJsonObject c = Defaults();
		if(r->error() == QNetworkReply::NoError)
		{
			const QJsonObject o = QJsonDocument::fromJson(r->readAll()).object();
			for(auto it = o.begin(); it != o.end(); ++it)
				c[it.key()] = it.value();
		}
		else
			qCInfo(apRoute).noquote() << "[anyplay-route] route.json:" << r->errorString() << "(типові параметри)";
		cfg = c;
		lp.water_br = cfg["water_br"].toInt(80);
		lp.water_bg = cfg["water_bg"].toInt(10);
		lp.dark = cfg["dark"].toInt(70);
		const QJsonArray roi = cfg["roi"].toArray();
		for(int i = 0; i < 4 && i < roi.size(); i++)
			lp.roi[i] = roi[i].toDouble();
		lp.scale_min = cfg["scale_min"].toDouble(4);
		lp.scale_max = cfg["scale_max"].toDouble(48);
		lp.scales = cfg["scales"].toInt(26);
		lp.min_score = cfg["min_score"].toDouble(0.8);
		lp.min_water = cfg["min_water"].toDouble(0.03);
		lp.max_water = cfg["max_water"].toDouble(0.97);
		params_ok = true;
		if(step != Step::Prepare)
			return;
		if(!cfg["enabled"].toBool(true))
		{
			Fail(tr("Маршрут у грі тимчасово вимкнено."));
			return;
		}
		LoadReference();
		Ready();
	});
}

void AnyPlayRoute::LoadReference()
{
	const QString tiles = cfg["tiles"].toString();
	const QString tag = QString::fromLatin1(QCryptographicHash::hash((tiles + cfg["tile_z"].toVariant().toString()).toUtf8(), QCryptographicHash::Sha1).toHex().left(12));
	if(ref_loading)
		return;
	if(!ref_img.isNull() && tag == ref_tag)
	{
		UseReference();   // плитки ті самі; маску перебудувати, лише якщо змінились кольори води
		return;
	}
	ref_tag = tag;
	ref_ok = false;
	const double units = cfg["tile_units"].toDouble(16);
	const QJsonArray o = cfg["origin"].toArray(), e = cfg["extent"].toArray();
	const double ox = o[0].toDouble(), oy = o[1].toDouble();
	double ext[4];
	for(int i = 0; i < 4; i++)
		ext[i] = e[i].toDouble();
	const QString cache = Dir() + QStringLiteral("/ref-") + tag + QStringLiteral(".png");
	QImage cached(cache);
	if(!cached.isNull())
	{
		ref_img = cached.convertToFormat(QImage::Format_RGB888);
		UseReference();
		return;
	}
	ref_loading = true;
	const double span = 256 * units;
	const int tx0 = static_cast<int>(std::floor((ext[0] - ox) / span)), tx1 = static_cast<int>(std::floor((ext[2] - ox - 1) / span));
	const int ty0 = static_cast<int>(std::floor((oy - ext[3]) / span)), ty1 = static_cast<int>(std::floor((oy - ext[1] - 1) / span));
	auto canvas = std::make_shared<QImage>((tx1 - tx0 + 1) * 256, (ty1 - ty0 + 1) * 256, QImage::Format_RGB888);
	canvas->fill(QColor(47, 144, 176));
	auto left = std::make_shared<int>((tx1 - tx0 + 1) * (ty1 - ty0 + 1));
	auto failed = std::make_shared<int>(0);
	const int z = cfg["tile_z"].toInt(1);
	for(int ty = ty0; ty <= ty1; ty++)
		for(int tx = tx0; tx <= tx1; tx++)
		{
			QString u = tiles;
			u.replace(QStringLiteral("{z}"), QString::number(z)).replace(QStringLiteral("{x}"), QString::number(tx)).replace(QStringLiteral("{y}"), QString::number(ty));
			QNetworkRequest req{QUrl(u)};
			req.setTransferTimeout(8000);
			QNetworkReply *r = net->get(req);
			connect(r, &QNetworkReply::finished, this, [=]() {
				r->deleteLater();
				QImage t;
				if(r->error() == QNetworkReply::NoError && t.loadFromData(r->readAll()))
				{
					QPainter p(canvas.get());
					p.drawImage((tx - tx0) * 256, (ty - ty0) * 256, t);
				}
				else if(r->error() != QNetworkReply::ContentNotFoundError)
					(*failed)++;
				if(--(*left) > 0)
					return;
				ref_loading = false;
				if(*failed > 0)
				{
					qCWarning(apRoute).noquote() << "[anyplay-route] плиток не завантажилось:" << *failed;
					if(step == Step::Prepare)
						Fail(tr("Не вдалося завантажити карту місцевості. Перевір інтернет і спробуй ще раз."));
					return;
				}
				const QImage crop = canvas->copy(static_cast<int>((ext[0] - ox) / units) - tx0 * 256, static_cast<int>((oy - ext[3]) / units) - ty0 * 256,
				                                 static_cast<int>((ext[2] - ext[0]) / units), static_cast<int>((ext[3] - ext[1]) / units));
				QDir().mkpath(Dir());
				crop.save(cache);
				ref_img = crop.convertToFormat(QImage::Format_RGB888);
				UseReference();
				Ready();
			});
		}
}

void AnyPlayRoute::UseReference()
{
	const QString tag = ref_tag + QStringLiteral("/%1/%2/%3").arg(lp.water_br).arg(lp.water_bg).arg(lp.dark);
	if(ref_ok && tag == mask_tag)
		return;
	const double units = cfg["tile_units"].toDouble(16);
	const QJsonArray e = cfg["extent"].toArray();
	double ext[4];
	for(int i = 0; i < 4; i++)
		ext[i] = e[i].toDouble();
	auto loc = std::make_shared<AnyPlayMapLocator>();
	ref_ok = loc->SetReference(ref_img.constBits(), ref_img.width(), ref_img.height(), ref_img.bytesPerLine(), units, ext, lp);
	if(ref_ok)
	{
		locator = loc;
		mask_tag = tag;
	}
	qCInfo(apRoute).noquote() << "[anyplay-route] карта місцевості" << ref_img.width() << "x" << ref_img.height() << (ref_ok ? "готова" : "не вийшла");
}

void AnyPlayRoute::Ready()
{
	if(step != Step::Prepare || !params_ok || ref_loading)
		return;
	if(!ref_ok || !locator)
	{
		Fail(tr("Не вдалося підготувати карту місцевості для маршруту."));
		return;
	}
	QSettings st;
	if(qAbs(st.value(QStringLiteral("anyplay/route_push")).toDouble() - cfg["push"].toDouble(1.0)) < 1e-6)
		rate = st.value(QStringLiteral("anyplay/route_rate")).toDouble();
	Next(0, Step::WaitIdle);
}

void AnyPlayRoute::Next(int ms, Step s)
{
	step = s;
	timer->start(qMax(0, ms));
}

void AnyPlayRoute::Press(uint32_t buttons, int ms)
{
	pad.buttons = buttons;
	emit Pad(pad);
	// 196: маршрут могли зупинити раніше, ніж кнопку відпущено (Release уже все відпустив). Тоді тут нічого не шлемо:
	// інакше програма знову забирала керування, і джойстик гравця зависав
	QTimer::singleShot(ms, this, [this, gen = pad_gen]() {
		if(gen != pad_gen)
			return;
		pad.buttons = 0;
		emit Pad(pad);
	});
}

void AnyPlayRoute::Stick(double x, double y)
{
	pad.left_x = static_cast<int16_t>(qBound(-1.0, x, 1.0) * 32767);
	pad.left_y = static_cast<int16_t>(qBound(-1.0, y, 1.0) * 32767);
	emit Pad(pad);
}

void AnyPlayRoute::Release()
{
	pad_gen++;
	chiaki_controller_state_set_idle(&pad);
	emit Pad(pad);
}

void AnyPlayRoute::Finish(int ms)
{
	QTimer::singleShot(ms, this, [this]() {
		if(Busy())
			return;   // уже почався новий маршрут
		Release();
		emit Released();
	});
}

void AnyPlayRoute::Cancel(const QString &why)
{
	if(!Busy())
		return;
	Fail(why);
}

void AnyPlayRoute::Fail(const QString &text)
{
	qCInfo(apRoute).noquote() << "[anyplay-route] стоп:" << text << "кроків" << moves << "fit" << fit.score << fit.s << fit.cx << fit.cy;
	// карта гри відкрита (бачили її на кадрі) — закрити, щоб клієнт не лишився в меню гри; якщо карти не бачили,
	// нічого не тиснемо: ○ у самій грі щось робить
	const bool close = map_seen;
	// 196: тачпад уже натиснуто, а карта ще відкривається: керування віддаємо одразу, а карту, щойно з'явиться, закриємо
	const bool late = !map_seen && opens > 0 && open_since.isValid() && open_since.elapsed() < LateMs();
	timer->stop();
	Release();
	step = Step::Idle;
	frame_wanted = false;
	if(close)
		QTimer::singleShot(200, this, [this, gen = pad_gen]() {
			if(gen == pad_gen && !Busy())
				Press(Button(cfg["close"].toString()), 120);
		});
	Finish(close ? 600 : 0);
	emit Status(text, true);
	late_map = late;
	if(late)
		WatchLateMap();
}

int AnyPlayRoute::LateMs() const
{
	return cfg["open_wait_ms"].toInt(2200) + 800;
}

void AnyPlayRoute::WatchLateMap()
{
	if(!late_map || Busy())
		return;
	if(open_since.elapsed() > LateMs())
	{
		late_map = false;
		return;
	}
	emit WantFrame();
	QTimer::singleShot(300, this, &AnyPlayRoute::WatchLateMap);
}

void AnyPlayRoute::SaveFrame(const QImage &img, const QString &tag)
{
	if(!cfg["save_frames"].toBool(true) || frames_saved >= 40)
		return;
	if(frames_saved == 0)
	{
		QDir().mkpath(run_dir);
		// лишаємо останні 3 спроби
		QDir d(Dir());
		QStringList runs = d.entryList(QDir::Dirs | QDir::NoDotAndDotDot, QDir::Name);
		while(runs.size() > 3)
			QDir(Dir() + QStringLiteral("/") + runs.takeFirst()).removeRecursively();
	}
	frames_saved++;
	img.save(QStringLiteral("%1/%2-%3.jpg").arg(run_dir).arg(frames_saved, 2, 10, QLatin1Char('0')).arg(tag), "JPG", 85);
}

void AnyPlayRoute::Hold(bool left, int ms)
{
	(left ? pad.l2_state : pad.r2_state) = 255;
	emit Pad(pad);
	QTimer::singleShot(ms, this, [this, left, gen = pad_gen]() {
		if(gen != pad_gen)
			return;   // маршрут зупинили посеред наближення (див. Press)
		(left ? pad.l2_state : pad.r2_state) = 0;
		emit Pad(pad);
	});
}

void AnyPlayRoute::Ask(Step s, const QString &tag)
{
	step = s;
	frame_tag = tag;
	frame_wanted = true;
	emit WantFrame();
	timer->start(4000);   // кадр не прийшов — спробувати ще (Tick)
}

void AnyPlayRoute::Zoom(bool out, int ms, const QString &why)
{
	qCInfo(apRoute).noquote() << "[anyplay-route]" << (out ? "віддаляю" : "наближаю") << ms << "мс:" << why;
	Hold(out, ms);
	fit = APMapFit();     // масштаб змінився: попереднє положення вже не підказка
	last_ms = 0;
	last_err = 1e9;
	stuck = 0;
	Next(ms + cfg["zoom_wait_ms"].toInt(500), Step::Settling);
	settle_tag = QStringLiteral("zoom");
}

void AnyPlayRoute::Tick()
{
	switch(step)
	{
		case Step::Idle:
			return;
		case Step::Prepare:
			Fail(tr("Не вдалося підготувати маршрут: немає зв'язку з картою. Спробуй ще раз."));
			return;
		case Step::WaitIdle:
			if(user_busy && user_busy())
			{
				if(since.elapsed() > 20000)
				{
					Fail(tr("Маршрут скасовано: джойстик весь час натиснуто."));
					return;
				}
				Next(150, Step::WaitIdle);
				return;
			}
			// карта вже відкрита (клієнт сам відкрив) — не тиснемо тачпад, а одразу дивимось
			Ask(Step::CheckOpen, QStringLiteral("before"));
			return;
		case Step::Opening:
			Ask(Step::CheckOpen, QStringLiteral("open"));
			return;
		case Step::Settling:
			Ask(Step::Locating, settle_tag);
			return;
		case Step::CheckOpen:
		case Step::Locating:
			if(++attempts > 6)
			{
				Fail(tr("Не вдалося отримати картинку гри для маршруту."));
				return;
			}
			Ask(step, frame_tag);
			return;
		case Step::Moving:
			return;   // стік тримають, далі Settling
		case Step::Marking:
			qCInfo(apRoute).noquote() << "[anyplay-route] мітка:" << cfg["mark"].toString();
			Press(Button(cfg["mark"].toString()), 120);
			step = Step::Closing;
			timer->start(cfg["mark_wait_ms"].toInt(450));
			return;
		case Step::Closing:
		{
			const int presses = qMax(0, cfg["close_presses"].toInt(1));
			for(int i = 0; i < presses; i++)
				QTimer::singleShot(i * 450, this, [this, gen = pad_gen]() {
					if(gen == pad_gen)
						Press(Button(cfg["close"].toString()), 120);
				});
			step = Step::Idle;
			Finish(presses * 450 + 300);
			qCInfo(apRoute).noquote() << "[anyplay-route] готово за" << since.elapsed() << "мс, кроків" << moves << "швидкість" << rate;
			if(rate > 0)
			{
				// 195.1: наступний маршрут одразу робить великий крок, а не пробний
				QSettings st;
				st.setValue(QStringLiteral("anyplay/route_rate"), rate);
				st.setValue(QStringLiteral("anyplay/route_push"), cfg["push"].toDouble(1.0));
			}
			emit Status(place.isEmpty() ? tr("Маршрут прокладено. GPS гри веде туди.")
			                            : tr("Маршрут прокладено: %1. GPS гри веде туди.").arg(place), true);
			return;
		}
	}
}

void AnyPlayRoute::OnFrame(const QImage &frame)
{
	if(late_map && !Busy())
	{
		const QImage late = frame.convertToFormat(QImage::Format_RGBA8888);
		double score[3] = {0, 0, 0};
		if(!AnyPlayMapLocator::IsMapScreen(late.constBits(), late.width(), late.height(), late.bytesPerLine(), score))
			return;
		late_map = false;
		qCInfo(apRoute).noquote() << "[anyplay-route] карта відкрилась уже після зупинки, закриваю";
		Press(Button(cfg["close"].toString()), 120);
		Finish(300);
		return;
	}
	if(!frame_wanted || (step != Step::CheckOpen && step != Step::Locating))
		return;
	frame_wanted = false;
	timer->stop();
	attempts = 0;
	if(user_busy && user_busy())
	{
		Fail(tr("Маршрут скасовано: натиснуто джойстик."));
		return;
	}
	const QImage img = frame.convertToFormat(QImage::Format_RGBA8888);
	SaveFrame(img, frame_tag);
	double why[3] = {0, 0, 0};
	const bool is_map = AnyPlayMapLocator::IsMapScreen(img.constBits(), img.width(), img.height(), img.bytesPerLine(), why);
	if(step == Step::CheckOpen)
	{
		qCInfo(apRoute).noquote() << "[anyplay-route] карта гри на екрані:" << (is_map ? "так" : "ні")
		                          << QString::number(why[0], 'f', 2) << QString::number(why[1], 'f', 2) << QString::number(why[2], 'f', 2);
		if(!is_map && opens > 0 && open_since.isValid() && open_since.elapsed() < cfg["open_wait_ms"].toInt(2200))
		{
			// карта ще відкривається: дивимось частіше, а не чекаємо навмання (195.1)
			Next(cfg["open_poll_ms"].toInt(250), Step::Opening);
			return;
		}
		if(!is_map)
		{
			if(map_seen || opens >= cfg["open_tries"].toInt(2))
			{
				Fail(tr("Карта гри не відкрилась. Відкрий її вручну (тачпад або Options → Карта) і натисни «Маршрут у грі» ще раз."));
				return;
			}
			opens++;
			qCInfo(apRoute).noquote() << "[anyplay-route] відкриваю карту гри:" << cfg["open"].toString();
			Press(Button(cfg["open"].toString()), 150);
			open_since.start();
			Next(cfg["open_poll_ms"].toInt(250), Step::Opening);
			return;
		}
		map_seen = true;
		// карта відкривається впритул до гравця: віддалити, щоб на кадрі були береги (за ними й впізнаємо)
		Zoom(true, cfg["zoom_out_ms"].toInt(1600), QStringLiteral("огляд"));
		return;
	}
	if(!is_map)
	{
		// карту закрили (клієнт або сама гра): далі не тиснемо нічого
		map_seen = false;
		Fail(tr("Карту гри закрито, маршрут зупинено."));
		return;
	}
	const APMapLocatorParams params = lp;
	const APMapFit hint = fit;
	// після наближення (поки ще не впізнали): центр той самий, що перед наближенням, масштаб менший
	const bool near = fine && !hint.ok && fine_from > 0;
	const double ncx = fine_cx, ncy = fine_cy, nmin = qMax(0.5, fine_from / 12.0), nmax = fine_from * 1.05;
	const std::shared_ptr<AnyPlayMapLocator> loc = locator;
	QPointer<AnyPlayRoute> self(this);
	QThreadPool::globalInstance()->start([self, img, hint, params, loc, near, ncx, ncy, nmin, nmax]() {
		QElapsedTimer took;
		took.start();
		const APMapFit f = near ? loc->LocateNear(img.constBits(), img.width(), img.height(), img.bytesPerLine(), params, ncx, ncy, nmin, nmax)
		                        : loc->Locate(img.constBits(), img.width(), img.height(), img.bytesPerLine(), params, hint.ok ? &hint : nullptr);
		const qint64 ms = took.elapsed();
		QMetaObject::invokeMethod(QCoreApplication::instance(), [self, f, ms, w = img.width(), h = img.height()]() {
			if(self && self->Busy())
			{
				self->locate_ms = ms;
				self->OnFit(f, w, h);
			}
		}, Qt::QueuedConnection);
	});
}

void AnyPlayRoute::OnFit(const APMapFit &f, int w, int h)
{
	qCInfo(apRoute).noquote() << "[anyplay-route] карта на кадрі:" << (f.ok ? "так" : "ні") << "збіг" << QString::number(f.score, 'f', 2)
	                          << "масштаб" << QString::number(f.s, 'f', 2) << "центр" << qRound(f.cx) << qRound(f.cy)
	                          << "вода" << QString::number(f.water, 'f', 2) << (fine ? "(точно)" : "") << "за" << locate_ms << "мс";
	if(!f.ok)
	{
		fit = APMapFit();
		if(fine)
		{
			// наблизили, а там самі будинки чи вода: курсор уже був на місці перед наближенням — ставимо мітку
			qCInfo(apRoute).noquote() << "[anyplay-route] після наближення не впізнали, ставлю мітку там, де курсор";
			Next(150, Step::Marking);
			return;
		}
		if(moves > 0 && ++lost < 3)
		{
			Next(400, Step::Settling);   // карта ще їхала: ще кадр
			settle_tag = QStringLiteral("move");
			return;
		}
		if(!view_toggled)
		{
			// карта в 3D (нахилена) не схожа на карту зверху: «2D-вид»
			view_toggled = true;
			qCInfo(apRoute).noquote() << "[anyplay-route] перемикаю вид карти:" << cfg["view"].toString();
			Press(Button(cfg["view"].toString()), 150);
			settle_tag = QStringLiteral("view");
			Next(cfg["view_wait_ms"].toInt(900), Step::Settling);
			return;
		}
		if(!zoomed_more)
		{
			zoomed_more = true;
			Zoom(true, cfg["zoom_more_ms"].toInt(1200), QStringLiteral("ще далі"));
			return;
		}
		Fail(tr("Не вдалося впізнати карту гри. Постав мітку вручну: наведи курсор і натисни ✕."));
		return;
	}
	// після наближення центр мав лишитись тим самим: далеко — значить, впізнали не те; курсор уже був на місці
	if(fine && !fit.ok && std::hypot(f.cx - fine_cx, f.cy - fine_cy) > 40 * fine_from)
	{
		qCInfo(apRoute).noquote() << "[anyplay-route] після наближення центр далеко від очікуваного, ставлю мітку там, де курсор";
		Next(150, Step::Marking);
		return;
	}
	lost = 0;
	const APMapFit was = fit;
	fit = f;
	double px, py;
	AnyPlayMapLocator::ToScreen(f, w, h, tx, ty, &px, &py);
	const QJsonArray cur = cfg["cursor"].toArray();
	const double cxp = cur.size() > 0 ? cur[0].toDouble(0.5) * w : w / 2.0;
	const double cyp = cur.size() > 1 ? cur[1].toDouble(0.5) * h : h / 2.0;
	const double ex = px - cxp, ey = py - cyp, err = std::hypot(ex, ey);
	qCInfo(apRoute).noquote() << "[anyplay-route] до місця" << qRound(err) << "точок (" << qRound(ex) << qRound(ey) << ")";
	if(err <= cfg["tolerance_px"].toDouble(5))
	{
		// курсор на місці; якщо карта ще далеко (великий масштаб) — наблизити й довести точніше
		const int zin = cfg["zoom_in_ms"].toInt(900);
		// 195.1: уже ближче за mark_units одиниць карти — наближати немає сенсу, це лише зайві 1,5 с
		if(!fine && zin > 0 && f.s > cfg["fine_scale"].toDouble(5) && err * f.s > cfg["mark_units"].toDouble(25))
		{
			fine = true;
			fine_from = f.s;
			fine_cx = f.cx;
			fine_cy = f.cy;
			Zoom(false, zin, QStringLiteral("точніше"));
			return;
		}
		Next(150, Step::Marking);
		return;
	}
	// не наближаємось кілька кроків поспіль — курсор гри поводиться не так, як ми думаємо
	if(was.ok && err > last_err - 1.5)
		stuck++;
	else
		stuck = 0;
	if(stuck >= 4 || ++moves > cfg["max_moves"].toInt(40))
	{
		Fail(tr("Не вдалося довести курсор гри до місця. Постав мітку вручну: наведи курсор і натисни ✕."));
		return;
	}
	// скільки курсор пройшов за минулий крок: звідси швидкість курсора гри (вона в кожній грі й масштабі своя)
	if(was.ok && last_ms > 0 && last_full)
	{
		const double moved = ((last_ex - ex) * last_ex + (last_ey - ey) * last_ey) / qMax(1.0, last_err);
		const double measured = moved / last_ms;
		if(measured > 0.01)
			rate = rate > 0 ? 0.5 * rate + 0.5 * measured : measured;
	}
	last_err = err;
	last_ex = ex;
	last_ey = ey;
	// стік у бік місця; тримаємо стільки, скільки треба, щоб дійти (з запасом 0,85, щоб не проскочити),
	// поки швидкість невідома — пробний короткий крок
	const double push = cfg["push"].toDouble(0.6);
	const int base = cfg["move_ms"].toInt(180);
	const int want = rate > 0 ? static_cast<int>(0.85 * err / rate + 0.5) : static_cast<int>(base * qMin(1.0, err / 150.0) + 0.5);
	const int min_ms = cfg["min_move_ms"].toInt(35);
	const int ms = qBound(min_ms, want, cfg["max_move_ms"].toInt(1200));
	// зовсім близько: навіть найкоротший крок проскочить — стік слабше (але не в мертву зону стіка гри)
	double p = push;
	if(rate > 0 && want < min_ms)
		p = qMax(cfg["push_min"].toDouble(0.3), push * want / min_ms);
	last_full = p >= push;
	last_ms = ms;
	// 195.1: куди приблизно приїде карта — підказка для наступного кадру (без неї після довгого кроку пошук іде по всій
	// карті, ~0,5 с)
	if(rate > 0 && last_full)
	{
		const double go = qMin(err, rate * ms);
		fit.cx += go * ex / err * f.s;
		fit.cy -= go * ey / err * f.s;
	}
	Stick(p * ex / err, p * ey / err);
	step = Step::Moving;
	QPointer<AnyPlayRoute> self(this);
	QTimer::singleShot(ms, this, [self]() {
		if(!self || !self->Busy())
			return;
		self->Release();
		self->settle_tag = QStringLiteral("move");
		self->Next(self->cfg["settle_ms"].toInt(240), Step::Settling);
	});
}
