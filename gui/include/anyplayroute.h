// AnyPlay 191: «Маршрут у грі». Клієнт обрав місце на нашій карті GTA VI (gta6map.io), а програма сама ставить туди
// мітку в самій грі: відкриває карту гри (тачпад), впізнає на кадрі, яку частину Леоніди видно (AnyPlayMapLocator),
// веде курсор гри лівим стіком до місця, натискає ✕ (мітка, GPS гри прокладає маршрут) і закриває карту.
// Параметри (кольори води, де курсор, швидкість стіка, кнопки) — у route.json на сервері бота (/app/gta6map/route.json),
// тож їх можна підлаштувати без нової збірки. Кадри, які програма бачила, зберігаються (останні 3 спроби) у
// <дані програми>/anyplay-route: з них налаштовується впізнавання. Журнал: рядки [anyplay-route].
#pragma once

#include "anyplaymaplocator.h"

#include <chiaki/controller.h>

#include <QObject>
#include <QImage>
#include <QJsonObject>
#include <QString>
#include <QElapsedTimer>
#include <functional>
#include <memory>

class QNetworkAccessManager;
class QTimer;

class AnyPlayRoute : public QObject
{
	Q_OBJECT

	public:
		explicit AnyPlayRoute(QObject *parent = nullptr);
		bool Busy() const { return step != Step::Idle; }
		// x, y — координати місця на карті сайту (проєкція leonida); server — адреса сервера бота
		void Start(double x, double y, const QString &name, const QString &server);
		void Cancel(const QString &why);
		// кадр гри (RGBA), який попросили сигналом WantFrame
		void OnFrame(const QImage &frame);
		// чи клієнт сам щось тисне на геймпаді (тоді зупиняємось, щоб не боротися з ним)
		std::function<bool()> user_busy;

	signals:
		void WantFrame();
		void Pad(const ChiakiControllerState &state);
		void Status(const QString &text, bool done);
		void Released();   // останню кнопку відпущено: керування можна віддати клієнту

	private:
		enum class Step { Idle, Prepare, WaitIdle, Opening, Locating, Moving, Settling, Marking, Closing };
		void LoadParams(const QString &server);
		void LoadReference();
		void Ready();
		void Next(int ms, Step s);
		void Tick();
		void Press(uint32_t buttons, int ms);
		void Stick(double x, double y);
		void Release();
		void Finish(int ms);
		void Fail(const QString &text);
		void SaveFrame(const QImage &img, const QString &tag);
		QString Dir() const;
		uint32_t Button(const QString &name) const;

		Step step = Step::Idle;
		QNetworkAccessManager *net = nullptr;
		QTimer *timer = nullptr;
		std::shared_ptr<AnyPlayMapLocator> locator;   // фоновий пошук тримає свою копію вказівника
		bool ref_ok = false, params_ok = false, ref_loading = false;
		QString ref_tag, mask_tag;       // які плитки завантажено; з якими кольорами води зроблено маску
		QImage ref_img;                  // місцевість (RGB), щоб перебудувати маску без завантаження
		void UseReference();
		QJsonObject cfg;                 // route.json
		APMapLocatorParams lp;
		APMapFit fit;
		double tx = 0, ty = 0;           // куди
		QString place;
		QString run_dir;
		int frames_saved = 0, attempts = 0, moves = 0, stuck = 0;
		double last_err = 1e9;
		double last_ex = 0, last_ey = 0;   // куди було місце відносно курсора перед останнім кроком
		int last_ms = 0;                   // скільки тримали стік
		bool last_full = true;             // останній крок був повним стіком (лише такі міряють швидкість)
		double rate = 0;                   // точок кадру за мс при стіку push (вимірюється по ходу)
		bool frame_wanted = false;
		QElapsedTimer since;
		ChiakiControllerState pad;
};
