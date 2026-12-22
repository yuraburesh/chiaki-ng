#include "anyplayroute.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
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
		{"water_br", 60}, {"water_bg", 10}, {"dark", 40},
		{"roi", QJsonArray{0.0, 0.09, 1.0, 0.92}},
		{"scale_min", 4}, {"scale_max", 48}, {"scales", 26}, {"min_score", 0.55},
		{"open", "TOUCHPAD"}, {"open_wait_ms", 1700}, {"mark", "CROSS"}, {"close", "MOON"}, {"close_presses", 1},
		{"cursor", QJsonArray{0.5, 0.5}},        // де курсор гри на кадрі (частки): посередині, карта їде під ним
		{"tolerance_px", 5},                     // наскільки близько до місця (точки кадру висотою 1080)
		{"push", 0.6}, {"push_min", 0.3}, {"move_ms", 180}, {"min_move_ms", 35}, {"max_move_ms", 1200},
		{"settle_ms", 240}, {"max_moves", 40}, {"save_frames", true}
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
	rate = 0;
	last_full = true;
	frame_wanted = false;
	since.start();
	run_dir = Dir() + QStringLiteral("/") + QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss"));
	qCInfo(apRoute).noquote() << "[anyplay-route] start" << name << x << y;
	emit Status(name.isEmpty() ? tr("Прокладаю маршрут. Кілька секунд не чіпайте джойстик.")
	                           : tr("Прокладаю маршрут: %1. Кілька секунд не чіпайте джойстик.").arg(name), false);
	step = Step::Prepare;
	params_ok = false;
	LoadParams(server);   // далі LoadReference (плитки з route.json), потім Ready
	timer->start(20000);  // запасний вихід: щось не завантажилось   // запасний вихід: щось не завантажилось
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
		lp.water_br = cfg["water_br"].toInt(60);
		lp.water_bg = cfg["water_bg"].toInt(10);
		lp.dark = cfg["dark"].toInt(40);
		const QJsonArray roi = cfg["roi"].toArray();
		for(int i = 0; i < 4 && i < roi.size(); i++)
			lp.roi[i] = roi[i].toDouble();
		lp.scale_min = cfg["scale_min"].toDouble(4);
		lp.scale_max = cfg["scale_max"].toDouble(48);
		lp.scales = cfg["scales"].toInt(26);
		lp.min_score = cfg["min_score"].toDouble(0.55);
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
						Fail(tr("Не вдалося завантажити карту місцевості. Перевірте інтернет і спробуйте ще раз."));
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
	QTimer::singleShot(ms, this, [this]() { pad.buttons = 0; emit Pad(pad); });
}

void AnyPlayRoute::Stick(double x, double y)
{
	pad.left_x = static_cast<int16_t>(qBound(-1.0, x, 1.0) * 32767);
	pad.left_y = static_cast<int16_t>(qBound(-1.0, y, 1.0) * 32767);
	emit Pad(pad);
}

void AnyPlayRoute::Release()
{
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
	// Opening: кнопку вже натиснуто, карта гри саме відкривається — закриваємо, щойно вона відкриється
	const bool opening = step == Step::Opening;
	const bool map_open = opening || step == Step::Locating || step == Step::Moving || step == Step::Settling || step == Step::Marking;
	const int wait = opening ? qMax(0, timer->remainingTime()) : 0;
	timer->stop();
	Release();
	step = Step::Idle;
	frame_wanted = false;
	// карта гри відкрита — закрити, щоб клієнт не лишився в меню гри
	if(map_open)
		QTimer::singleShot(wait, this, [this]() {
			if(!Busy())
				Press(Button(cfg["close"].toString()), 120);
		});
	Finish(map_open ? wait + 400 : 0);
	emit Status(text, true);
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

void AnyPlayRoute::Tick()
{
	switch(step)
	{
		case Step::Idle:
			return;
		case Step::Prepare:
			Fail(tr("Не вдалося підготувати маршрут: немає зв'язку з картою. Спробуйте ще раз."));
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
			qCInfo(apRoute).noquote() << "[anyplay-route] відкриваю карту гри:" << cfg["open"].toString();
			Press(Button(cfg["open"].toString()), 120);
			Next(cfg["open_wait_ms"].toInt(1700), Step::Opening);
			return;
		case Step::Opening:
		case Step::Settling:
			if(step == Step::Opening)
				step = Step::Locating;
			else
				step = Step::Moving;
			frame_wanted = true;
			emit WantFrame();
			timer->start(4000);   // кадр не прийшов — спробувати ще
			return;
		case Step::Locating:
		case Step::Moving:
			if(++attempts > 6)
			{
				Fail(tr("Не вдалося отримати картинку гри для маршруту."));
				return;
			}
			frame_wanted = true;
			emit WantFrame();
			timer->start(4000);
			return;
		case Step::Marking:
			qCInfo(apRoute).noquote() << "[anyplay-route] мітка:" << cfg["mark"].toString();
			Press(Button(cfg["mark"].toString()), 120);
			step = Step::Closing;
			timer->start(700);
			return;
		case Step::Closing:
		{
			const int presses = qMax(0, cfg["close_presses"].toInt(1));
			for(int i = 0; i < presses; i++)
				QTimer::singleShot(i * 450, this, [this]() { Press(Button(cfg["close"].toString()), 120); });
			step = Step::Idle;
			Finish(presses * 450 + 300);
			qCInfo(apRoute).noquote() << "[anyplay-route] готово за" << since.elapsed() << "мс, кроків" << moves;
			emit Status(place.isEmpty() ? tr("Маршрут прокладено. GPS гри веде туди.")
			                            : tr("Маршрут прокладено: %1. GPS гри веде туди.").arg(place), true);
			return;
		}
	}
}

void AnyPlayRoute::OnFrame(const QImage &frame)
{
	if(!frame_wanted || (step != Step::Locating && step != Step::Moving))
		return;
	frame_wanted = false;
	timer->stop();
	if(user_busy && user_busy())
	{
		Fail(tr("Маршрут скасовано: ви натиснули джойстик."));
		return;
	}
	const QImage img = frame.convertToFormat(QImage::Format_RGBA8888);
	SaveFrame(img, step == Step::Locating ? QStringLiteral("map") : QStringLiteral("move"));
	const APMapFit hint = fit;
	const APMapLocatorParams params = lp;
	const std::shared_ptr<AnyPlayMapLocator> loc = locator;
	QPointer<AnyPlayRoute> self(this);
	QThreadPool::globalInstance()->start([self, img, hint, params, loc]() {
		const APMapFit f = loc->Locate(img.constBits(), img.width(), img.height(), img.bytesPerLine(), params, hint.ok ? &hint : nullptr);
		QMetaObject::invokeMethod(QCoreApplication::instance(), [self, f, w = img.width(), h = img.height()]() {
			if(!self || !self->Busy())
				return;
			AnyPlayRoute *r = self.data();
			qCInfo(apRoute).noquote() << "[anyplay-route] карта на кадрі:" << (f.ok ? "так" : "ні") << "збіг" << QString::number(f.score, 'f', 2)
			                          << "масштаб" << QString::number(f.s, 'f', 2) << "центр" << qRound(f.cx) << qRound(f.cy);
			if(!f.ok)
			{
				if(++r->attempts >= 3)
				{
					r->Fail(tr("Не вдалося впізнати карту гри. Поставте мітку вручну: тачпад, наведіть курсор, ✕."));
					return;
				}
				r->fit = APMapFit();
				r->Next(500, r->step == Step::Moving ? Step::Settling : Step::Opening);
				return;
			}
			r->attempts = 0;
			const APMapFit was = r->fit;
			r->fit = f;
			double px, py;
			AnyPlayMapLocator::ToScreen(f, w, h, r->tx, r->ty, &px, &py);
			const QJsonArray cur = r->cfg["cursor"].toArray();
			const double cxp = cur.size() > 0 ? cur[0].toDouble(0.5) * w : w / 2.0;
			const double cyp = cur.size() > 1 ? cur[1].toDouble(0.5) * h : h / 2.0;
			const double ex = px - cxp, ey = py - cyp, err = std::hypot(ex, ey);
			qCInfo(apRoute).noquote() << "[anyplay-route] до місця" << qRound(err) << "точок (" << qRound(ex) << qRound(ey) << ")";
			if(err <= r->cfg["tolerance_px"].toDouble(5))
			{
				r->Next(150, Step::Marking);
				return;
			}
			// не наближаємось кілька кроків поспіль — курсор гри поводиться не так, як ми думаємо
			if(was.ok && err > r->last_err - 1.5)
				r->stuck++;
			else
				r->stuck = 0;
			if(r->stuck >= 4 || ++r->moves > r->cfg["max_moves"].toInt(40))
			{
				r->Fail(tr("Не вдалося довести курсор гри до місця. Поставте мітку вручну: тачпад, наведіть курсор, ✕."));
				return;
			}
			// скільки курсор пройшов за минулий крок: звідси швидкість курсора гри (вона в кожній грі й масштабі своя)
			if(was.ok && r->last_ms > 0 && r->last_full)
			{
				const double moved = ((r->last_ex - ex) * r->last_ex + (r->last_ey - ey) * r->last_ey) / qMax(1.0, r->last_err);
				const double measured = moved / r->last_ms;
				if(measured > 0.01)
					r->rate = r->rate > 0 ? 0.5 * r->rate + 0.5 * measured : measured;
			}
			r->last_err = err;
			r->last_ex = ex;
			r->last_ey = ey;
			// стік у бік місця; тримаємо стільки, скільки треба, щоб дійти (з запасом 0,85, щоб не проскочити),
			// поки швидкість невідома — пробний короткий крок
			const double push = r->cfg["push"].toDouble(0.6);
			const int base = r->cfg["move_ms"].toInt(180);
			const int want = r->rate > 0 ? static_cast<int>(0.85 * err / r->rate + 0.5) : static_cast<int>(base * qMin(1.0, err / 150.0) + 0.5);
			const int min_ms = r->cfg["min_move_ms"].toInt(35);
			const int ms = qBound(min_ms, want, r->cfg["max_move_ms"].toInt(1200));
			// зовсім близько: навіть найкоротший крок проскочить — стік слабше (але не в мертву зону стіка гри)
			double p = push;
			if(r->rate > 0 && want < min_ms)
				p = qMax(r->cfg["push_min"].toDouble(0.3), push * want / min_ms);
			r->last_full = p >= push;
			r->last_ms = ms;
			r->Stick(p * ex / err, p * ey / err);
			r->step = Step::Moving;
			QTimer::singleShot(ms, r, [self]() {
				if(!self || !self->Busy())
					return;
				self->Release();
				self->Next(self->cfg["settle_ms"].toInt(240), Step::Settling);
			});
		}, Qt::QueuedConnection);
	});
}
